// The sound of a game that runs ahead of its output, as when a person skips
// through it.
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

import 'support/bridge_fixture.dart';

void main() {
  useSliceFixture();

  /// A voice line from [from] to [to].
  Map<String, Object?> line(double from, double to) => resource(
    resName: 'bbbb000000000007',
    typeCrc: TypeCrc.languageRes,
    resLength: to - from,
    blocks: [(from, to)],
    values: [
      kv('float', 'Time', [sample(from, 0), sample(to, to - from)]),
      kv('float', 'contribution', [sample(0, 1)]),
    ],
  );

  /// Music, a sound from 0.5 to 1.5 s and lines from 0.5 to 3.5 and from 4.2 to
  /// 6 s.
  (Runtime, AudioBridge, Recorder) start() {
    manifest([
      {
        'name': 'audio_music_interface_x',
        'kind': 'other',
        'skeleton': null,
        'keys': {
          'Sound Music - Event Name': eventName('dddd000000000002'),
          'Sound Music - Play': true,
        },
        'props': ['module_sound_music_interface.prop'],
      },
      {
        'name': 'audio_event_emitter_Amb',
        'kind': 'other',
        'skeleton': null,
        'keys': {
          'Sound Event Emitter - Event Name': eventName('dddd000000000001'),
        },
        'props': ['module_soundevent_emitter.prop'],
      },
    ]);
    fx.chore(
      'v.chore',
      chore(
        'v.chore',
        8,
        [
          line(0.5, 3.5),
          resource(
            resName: '5555000000000001',
            agentResource: true,
            flags: 0x8,
            values: [
              kv('bool', 'Sound Event Emitter - Play', [
                sample(0, false, 1),
                sample(0.5, true, 1),
                sample(1.5, false, 1),
              ]),
            ],
          ),
          line(4.2, 6),
        ],
        [
          ('Jesse', [0, 2]),
          ('audio_event_emitter_Amb', [1]),
        ],
      ),
    );
    final (rt, b, r) = setup();
    rt.playChore('v.chore');
    return (rt, b, r);
  }

  /// Runs [seconds] ahead of the output [r].
  Future<void> skip(Runtime rt, AudioBridge b, Recorder r, double seconds) =>
      (() async {
        b
          ..leave()
          ..sink = Recorder();
        await run(rt, b, seconds);
        b
          ..sink = r
          ..arrive(quiet: 0.8);
      })();

  int idOf(Recorder r, String path) =>
      r.of<StartEvent>().singleWhere((s) => s.path == path).id;
  const voice = 'event:/Langs/Character 2D';

  test(
    'a skip ends the voice at once, the music plays on and what ended on the '
    'way stops',
    () async {
      final (rt, b, r) = start();
      await run(rt, b, 1);
      final music = idOf(r, 'event:/music/a'), amb = idOf(r, 'event:/amb');
      final said = idOf(r, voice);
      r.log.clear();
      b.leave();
      expect(r.of<StopEvent>().map((s) => s.id), [said]);
      b.sink = Recorder();
      await run(rt, b, 1);
      r.log.clear();
      b
        ..sink = r
        ..arrive();
      expect(r.of<StartEvent>(), isEmpty);
      expect(r.of<StopEvent>().map((s) => s.id), [amb]);
      expect(r.of<SetPaused>().map((s) => (s.id, s.paused)), [(music, false)]);
      // The line that is being said stays silent up to its end.
      r.log.clear();
      await run(rt, b, 1.8);
      expect(r.of<StartEvent>(), isEmpty);
      expect(r.log.where((e) => e.$2.id == said), isEmpty);
      // The next one plays from its start.
      await run(rt, b, 0.6);
      expect(r.of<StartEvent>().single.path, voice);
      expect(r.of<StartEvent>().single.seek, lessThan(0.1));
    },
  );

  test(
    'a line that starts right after a skip waits for the next one',
    () async {
      final (rt, b, r) = start();
      await run(rt, b, 0.2);
      await skip(rt, b, r, 3.9);
      r.log.clear();
      await run(rt, b, 0.6);
      expect(r.of<StartEvent>(), isEmpty);
      await run(rt, b, 0.4);
      // It joins in where the line is by then, with its volume.
      final s = r.of<StartEvent>().single;
      expect(s.path, voice);
      expect(s.seek, greaterThan(0.6));
      expect(r.of<SetVolume>().where((v) => v.id == s.id), isNotEmpty);
    },
  );

  test('skip after skip lets no line be heard', () async {
    final (rt, b, r) = start();
    await run(rt, b, 0.2);
    r.log.clear();
    for (var i = 0; i < 10; i++) {
      await skip(rt, b, r, 0.2);
      await run(rt, b, 0.3);
    }
    expect(r.of<StartEvent>().where((s) => s.path == voice), isEmpty);
  });
}
