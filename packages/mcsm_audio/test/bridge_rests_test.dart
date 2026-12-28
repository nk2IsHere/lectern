// The rests of a chore's sounds after its end, with the mod Original Game
// Fixes and without it.
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

import 'support/bridge_fixture.dart';
import 'support/event_json.dart';

const _names = {
  'aaaa000000000001': 'event:/door',
  'aaaa000000000002': 'event:/rumble',
  'aaaa000000000003': 'event:/song',
  'aaaa000000000004': 'event:/bell',
  'aaaa000000000005': 'event:/mix',
};

List<EventBank> _banks() => [
  EventBank.fromJson({
    'events': [
      for (final (path, seconds, bus) in [
        ('event:/door', 2, 'bus:/SFX/Hard FX'),
        ('event:/rumble', 20, 'bus:/SFX/Hard FX'),
        ('event:/song', 20, 'bus:/Music/Score'),
        ('event:/mix', 20, 'bus:/'),
        ('event:/Langs/Character 2D', 0, 'bus:/Voice/Langs'),
      ])
        event(
          path,
          placements: [
            if (seconds > 0)
              placed(single('a'), start: 0, length: 48000 * seconds),
          ],
          outputPath: bus,
        ),
      event(
        'event:/bell',
        placements: [placed(single('a'), start: 0, length: 48000 * 20)],
        outputPath: 'bus:/SFX/Hard FX',
        masterProperties: [
          prop(
            0,
            modulators: [
              {
                'type': 'ahdsr',
                'initial': -80.0,
                'peak': 0.0,
                'sustain': 0.0,
                'attack': 0.0,
                'hold': 0.0,
                'decay': 0.0,
                'release': 1.0,
              },
            ],
          ),
        ],
      ),
    ],
  }, name: 'Test'),
];

(Runtime, AudioBridge, Recorder) _setup({required bool fixes, bool s2 = true}) {
  final rt = Runtime(SliceIndex(fx.path, fixes: fixes))
    ..engine.rules = s2 ? EngineRules.minecraft2 : EngineRules.gameApp;
  final r = Recorder();
  return (rt, AudioBridge(rt, _banks(), r, symbols: symbols), r);
}

/// The chore `c.chore` of one second with the event [ref] from its start.
void _sound(String ref) => fx.chore(
  'c.chore',
  chore(
    'c.chore',
    1,
    [
      resource(
        resName: ref,
        typeCrc: TypeCrc.soundEvent,
        resLength: 20,
        blocks: [(0.1, 20)],
        values: [
          kv('float', 'Time', [sample(0.1, 0), sample(20, 1)]),
          kv('float', 'contribution', [sample(0, 0.8)]),
        ],
      ),
    ],
    [
      ('sfx', [0]),
    ],
  ),
);

void main() {
  useSliceFixture();

  Future<Recorder> play(String ref, {required bool fixes, bool s2 = true}) {
    fx.json('manifest.json', {
      'agents': [
        {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
        {'name': 'sfx', 'kind': 'other', 'skeleton': null},
      ],
      'references': [
        for (final MapEntry(:key, :value) in _names.entries)
          {'ref': key, 'kind': 'SoundEventData', 'event': value},
      ],
    });
    _sound(ref);
    final (rt, b, r) = _setup(fixes: fixes, s2: s2);
    rt.playChore('c.chore');
    return run(rt, b, 4).then((_) => r);
  }

  StopEvent stop(Recorder r) => r.of<StopEvent>().single;
  double stopAt(Recorder r) => r.log.singleWhere((e) => e.$2 is StopEvent).$1!;

  test('without the mod every sound stops as its chore ends', () async {
    for (final ref in _names.keys) {
      final r = await play(ref, fixes: false);
      expect(stop(r).keepTail, channelTail);
      expect(stop(r).fade, isFalse);
      expect(stopAt(r), closeTo(1, 0.1));
      expect(r.of<SetVolume>(), hasLength(1));
    }
  });

  test('a sound with a short rest plays out', () async {
    final r = await play('aaaa000000000001', fixes: true);
    expect(stop(r).keepTail, soundRest);
    expect(stopAt(r), closeTo(1, 0.1));
  });

  test('a long sound fades, music more slowly', () async {
    for (final s2 in [true, false]) {
      for (final (ref, time) in [
        ('aaaa000000000002', soundFade),
        ('aaaa000000000003', musicFade),
      ]) {
        final r = await play(ref, fixes: true, s2: s2);
        final volumes = [for (final v in r.of<SetVolume>()) v.volume];
        expect(volumes.first, closeTo(0.8, 1e-9));
        expect(volumes.last, 0);
        expect(volumes, [...volumes]..sort((a, b) => b.compareTo(a)));
        expect(stopAt(r), closeTo(1 + time, 0.1));
      }
    }
  });

  test('an event with a release of its own takes that', () async {
    final r = await play('aaaa000000000004', fixes: true);
    expect(stop(r).fade, isTrue);
    expect(stopAt(r), closeTo(1, 0.1));
  });

  test('a mix event stops as in the game', () async {
    final r = await play('aaaa000000000005', fixes: true);
    expect(stop(r).keepTail, channelTail);
    expect(stop(r).fade, isFalse);
  });

  test('a line that got its whole recording plays on after its chore, and the '
      'next line of its speaker ends it', () async {
    manifest(const []);
    Map<String, Object?> line(double from, double to) => resource(
      resName: 'bbbb000000000007',
      typeCrc: TypeCrc.languageRes,
      resLength: to - from,
      blocks: [(from, to)],
      values: [
        kv('float', 'Time', [sample(from, 0), sample(to, 1)]),
        kv('float', 'contribution', [
          sample(from, 0),
          sample(from + 1e-4, 1),
          sample(to - 1e-4, 1),
          sample(to, 0),
        ]),
      ],
    );
    // 48 kbit/s, thus 3 seconds.
    fx.voice('7.mp3', [0xff, 0xfb, 0x30, 0xc4], 18000);
    fx
      ..chore(
        'one.chore',
        chore(
          'one.chore',
          2.1,
          [line(0, 2)],
          [
            ('Jesse', [0]),
          ],
        ),
      )
      ..chore(
        'two.chore',
        chore(
          'two.chore',
          4,
          [line(0.3, 3.3)],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    for (final fixes in [false, true]) {
      final (rt, b, r) = _setup(fixes: fixes);
      rt.playChore('one.chore');
      await run(rt, b, 2.2);
      final zero = r.of<SetVolume>().where((v) => v.volume == 0);
      expect(zero, hasLength(fixes ? 0 : 1));
      expect(stop(r).keepTail, fixes ? lineOverlap : channelTail);
      rt.playChore('two.chore');
      await run(rt, b, 1);
      final first = r.of<StartEvent>().first.id;
      final ends = r.of<StopEvent>().where((s) => s.id == first);
      expect(ends, hasLength(fixes ? 2 : 1));
      if (fixes) expect(ends.last.keepTail, isNull);
    }
  });

  test('a session keeps the rest of a stop', () {
    for (final immediate in [true, false]) {
      final c = stopChannel(9, immediate: immediate, tail: soundRest);
      final back = commandFromJson(commandToJson(c)) as StopEvent;
      expect((back.fade, back.keepTail), (!immediate, soundRest));
    }
  });

  group('the music of a scene that is gone', () {
    /// Plays a second in the scene of the music and [after] seconds with that
    /// scene gone. The script is then [script] and the shown scene [bottom].
    /// A scene asks for the same music [again] seconds after the first went.
    Future<Recorder> leave({
      bool fixes = true,
      String script = 'NewWorld.lua',
      String bottom = 'adv_newWorld.scene',
      double after = 5,
      double? again,
    }) async {
      Map<String, Object?> music(String name) => {
        'name': name,
        'kind': 'other',
        'skeleton': null,
        'keys': {
          'Sound Music - Event Name': 'aaaa000000000003',
          'Sound Music - Play': true,
          'Sound Music - Volume': 0.6,
        },
        'props': ['module_sound_music_interface.prop'],
      };
      fx.json('manifest.json', {
        'agents': [music('audio_music_a'), music('audio_music_b')],
        'references': [
          for (final MapEntry(:key, :value) in _names.entries)
            {'ref': key, 'kind': 'SoundEventData', 'event': value},
        ],
      });
      final rt = Runtime(SliceIndex(fx.path, fixes: fixes))
        ..engine.rules = EngineRules.gameApp;
      final r = Recorder(), scenes = FakeScenes()..script = 'Throne.lua';
      scenes.bottom = 'adv_throne.scene';
      final live = {'audio_music_a'};
      final b = AudioBridge(
        rt,
        _banks(),
        r,
        symbols: symbols,
        agentLive: live.contains,
        scenes: scenes,
      );
      await run(rt, b, 1);
      live.clear();
      scenes
        ..script = script
        ..bottom = bottom;
      await run(rt, b, again ?? after);
      if (again != null) {
        live.add('audio_music_b');
        await run(rt, b, after - again);
      }
      return r;
    }

    List<double> volumes(Recorder r) => [
      for (final v in r.of<SetVolume>()) v.volume,
    ];

    test('fades once another part of the episode shows', () async {
      final r = await leave();
      expect(volumes(r).first, closeTo(0.6, 1e-6));
      expect(volumes(r).last, 0);
      expect(stopAt(r), closeTo(1 + leftMusicRest + leftMusicFade, 0.15));
    });

    test('goes on without the mod, in a recap and while a scene '
        'loads', () async {
      for (final r in [
        await leave(fixes: false),
        await leave(script: 'Throne.lua'),
        await leave(bottom: 'ui_subtitle.scene'),
      ]) {
        expect(r.of<StopEvent>(), isEmpty);
        expect(volumes(r), hasLength(1));
      }
    });

    test('goes on once when the new scene takes it over', () async {
      final soon = await leave(again: 0.3);
      expect(soon.of<StopEvent>(), isEmpty);
      expect(volumes(soon), hasLength(1));
      // In the middle of the fade it comes back from where it is.
      final amid = await leave(again: 1.5);
      expect(amid.of<StopEvent>(), isEmpty);
      expect(amid.of<StartEvent>(), hasLength(1));
      final least = volumes(amid).reduce((a, b) => a < b ? a : b);
      expect(least, closeTo(0.3, 0.05));
      expect(volumes(amid).last, closeTo(0.6, 1e-6));
      // Later the scene starts it anew, at its own volume.
      final late = await leave(again: 3.5);
      expect(late.of<StartEvent>(), hasLength(2));
      expect(volumes(late).last, closeTo(0.6, 1e-6));
    });
  });
}
