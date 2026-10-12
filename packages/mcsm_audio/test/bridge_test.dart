import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

import 'support/event_json.dart';

/// An audio parameter control (value kind 33: stays with the resource).
Map<String, Object?> audioCurve(String name, List<Map<String, Object?>> s) =>
    kv('float', name, s, flags: 0x21000000);

Map<String, Object?> eventName(String sym) => {
  r'$type': 'SoundEventName<0>',
  'Baseclass_SoundEventNameBase': {
    r'$type': 'SoundEventNameBase',
    'mEventGuid': {r'$sym': sym},
  },
};

Map<String, Object?> snapshotDef(String path) => {
  'guid': 's-$path',
  'path': path,
  'kind': 'snapshot',
  'snapshot': {
    'priority': 7,
    'entries': <Object?>[],
    'intensity': 100.0,
    'properties': <Object?>[],
  },
  'masterTrack': {
    'guid': 'sm-$path',
    'kind': 'MBUS',
    'volume': 0.0,
    'pitch': 0.0,
    'effects': <Object?>[],
    'sends': <Object?>[],
    'properties': <Object?>[],
  },
  'tracks': <Object?>[],
  'returns': <Object?>[],
  'properties': <Object?>[],
  'parameters': [parameter('Intensity', maximum: 100, defaultValue: 100)],
};

class Recorder implements AudioSink {
  final log = <(double?, AudioCommand)>[];
  @override
  void command(AudioCommand c, {double? at}) => log.add((at, c));
  Iterable<T> of<T extends AudioCommand>() =>
      log.map((e) => e.$2).whereType<T>();
}

void main() {
  late SliceFixture fx;
  setUp(() => fx = SliceFixture());
  tearDown(() => fx.close());

  /// The fixture's agents plus audio module agents, and events by symbol.
  void manifest(List<Map<String, Object?>> extra) => fx.json('manifest.json', {
    'agents': [
      {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
      {
        'name': 'Jesse',
        'kind': 'character',
        'skeleton': null,
        'keys': {'Voice Speaker - Dialog Event': eventName('cccc000000000001')},
      },
      {'name': 'sfx', 'kind': 'other', 'skeleton': null, 'props': <String>[]},
      ...extra,
    ],
    'references': [
      {
        'ref': 'aaaa000000000001',
        'kind': 'SoundEventData',
        'event': 'event:/hit',
      },
      {
        'ref': 'aaaa000000000002',
        'kind': 'SoundEventSnapshotData',
        'event': 'snapshot:/Verb',
      },
    ],
  });

  const symbols = {
    'cccc000000000001': 'event:/Langs/Character 2D',
    'dddd000000000001': 'event:/amb',
    'dddd000000000002': 'event:/music/a',
    'dddd000000000003': 'event:/music/b',
    'eeee000000000001': 'snapshot:/Room',
  };

  List<EventBank> banks() => [
    EventBank.fromJson({
      'events': [
        event(
          'event:/hit',
          placements: [placed(single('a'), start: 0, length: 48000)],
          parameters: [
            parameter('Pan', minimum: -1),
            parameter('logic_genderSFX', defaultValue: 1),
          ],
        ),
        event(
          'event:/Langs/Character 2D',
          parameters: [
            parameter('LangRes Trigger'),
            parameter('Langs EQ High'),
          ],
        ),
        event(
          'event:/amb',
          placements: [placed(single('a'), start: 0, length: 48000)],
          parameters: [parameter('Foo')],
        ),
        for (final m in ['a', 'b'])
          event(
            'event:/music/$m',
            placements: [placed(single('a'), start: 0, length: 480000)],
            parameters: [parameter('Stop Trigger'), parameter('track 1 vol')],
          ),
        snapshotDef('snapshot:/Verb'),
        snapshotDef('snapshot:/Room'),
      ],
    }, name: 'Test'),
  ];

  (Runtime, AudioBridge, Recorder) setup() {
    final rt = Runtime(SliceIndex(fx.path));
    final r = Recorder();
    final b = AudioBridge(rt, banks(), r, symbols: symbols);
    return (rt, b, r);
  }

  Future<void> run(Runtime rt, AudioBridge b, double seconds) async {
    for (var i = 0; i < (seconds * 60).round(); i++) {
      await rt.tick(1 / 60);
      b.update();
    }
  }

  // REPORT-pause: the block watcher starts nothing while the chore's bound
  // scene scale is ≤ 0.01; a playing channel is paused, then resumed.
  test(
    'a chore whose scene is paused starts no block and pauses its channels',
    () async {
      manifest(const []);
      fx.chore(
        'c.chore',
        chore(
          'c.chore',
          3,
          [
            resource(
              resName: 'aaaa000000000001',
              typeCrc: TypeCrc.soundEvent,
              resLength: 2,
              blocks: [(0.5, 2.5)],
              values: [
                kv('float', 'Time', [sample(0.5, 0), sample(2.5, 2)]),
              ],
            ),
          ],
          [
            ('sfx', [0]),
          ],
        ),
      );
      final (rt, b, r) = setup();
      var scale = 0.0;
      rt.playChore('c.chore').controller.sceneTimeScale = () => scale;
      await run(rt, b, 1);
      expect(r.of<StartEvent>(), isEmpty);
      scale = 1;
      await run(rt, b, 0.6);
      expect(r.of<StartEvent>(), hasLength(1));
      scale = 0;
      await run(rt, b, 0.5);
      expect(r.of<SetPaused>().map((p) => p.paused), [true]);
      scale = 1;
      await run(rt, b, 0.1);
      expect(r.of<SetPaused>().map((p) => p.paused), [true, false]);
    },
  );

  test('a SoundEventData block starts its event once on block entry (offset '
      'by the resource time under the 0.5 s tolerance); contribution is its '
      'volume; curves become parameters by Symbol; the chore end sends a '
      'Telltale stop', () async {
    manifest(const []);
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        3,
        [
          resource(
            resName: 'aaaa000000000001',
            typeCrc: TypeCrc.soundEvent,
            resLength: 1,
            blocks: [(1.0, 2.0)],
            values: [
              kv('float', 'Time', [sample(1, 0), sample(2, 1)]),
              kv('float', 'contribution', [sample(1, 0.5)]),
              audioCurve('pAN', [sample(0, 0.25)]),
              audioCurve('Unknown Curve', [sample(0, 3)]),
              audioCurve('Stop Trigger', [sample(0, 1)]),
            ],
            props: [
              {
                'type': 'Set<Symbol>',
                'key': {
                  r'$sym': symbolOf('Audio Logic Properties'),
                  'name': 'Audio Logic Properties',
                },
                'value': [
                  {
                    r'$sym': symbolOf('logic_genderSFX'),
                    'name': 'logic_genderSFX',
                  },
                ],
              },
            ],
          ),
        ],
        [
          ('sfx', [0]),
        ],
      ),
    );
    final (rt, b, r) = setup();
    rt.playChore('c.chore');
    await run(rt, b, 4);
    final starts = r.log.where((e) => e.$2 is StartEvent).toList();
    expect(starts, hasLength(1));
    final (at, s as StartEvent) = starts.single;
    expect(s.path, 'event:/hit');
    expect(at, closeTo(1.0, 2 / 60 + 1e-9));
    expect((s.resync, s.seek < 0.05), (0.5, true));
    expect(r.of<SetVolume>().first.volume, closeTo(0.5, 1e-9));
    final params = {for (final p in r.of<SetParameter>()) p.name: p.value};
    expect(params, {'Pan': 0.25, 'logic_genderSFX': 0.0});
    expect(r.of<StopChannel>(), hasLength(1));
    expect(r.of<StopEvent>(), isEmpty);
  });

  test('a voice line plays the speaker\'s Dialog Event with its file; '
      'contribution × LangRes Volume is its volume', () async {
    manifest(const []);
    fx.chore(
      'v.chore',
      chore(
        'v.chore',
        2,
        [
          resource(
            resName: 'bbbb000000000007',
            typeCrc: TypeCrc.languageRes,
            resLength: 1,
            blocks: [(0.5, 1.5)],
            values: [
              kv('float', 'contribution', [sample(0.5, 1)]),
              kv('float', 'LangRes Volume', [
                sample(0.5, 1.4),
              ], flags: 0x21000000),
              audioCurve('Langs EQ High', [sample(0, 0.8)]),
            ],
          ),
        ],
        [
          ('Jesse', [0]),
        ],
      ),
    );
    final (rt, b, r) = setup();
    rt.playChore('v.chore');
    await run(rt, b, 1);
    final s = r.of<StartEvent>().single;
    expect((s.path, s.voice), ('event:/Langs/Character 2D', '7.mp3'));
    expect(r.of<SetVolume>().first.volume, closeTo(1.4, 1e-9));
    final p = r.of<SetParameter>().single;
    expect(p.name, 'Langs EQ High');
    expect(p.value, closeTo(0.8, 1e-6));
  });

  test('a SoundEventSnapshotData resource: Intensity = 100 × contribution, '
      'stopped past its block end', () async {
    manifest(const []);
    fx.chore(
      's.chore',
      chore(
        's.chore',
        3,
        [
          resource(
            resName: 'aaaa000000000002',
            typeCrc: TypeCrc.soundSnapshot,
            resLength: 1,
            blocks: [(0.5, 1.5)],
            values: [
              kv('float', 'contribution', [sample(0, 0.3)]),
            ],
          ),
        ],
        [
          ('sfx', [0]),
        ],
      ),
    );
    final (rt, b, r) = setup();
    rt.playChore('s.chore');
    await run(rt, b, 1);
    expect(r.of<StartSnapshot>().single.path, 'snapshot:/Verb');
    expect(r.of<SetSnapshotParameter>().first.value, closeTo(30, 1e-6));
    expect(r.of<StopSnapshot>(), isEmpty);
    await run(rt, b, 1);
    expect(r.of<StopSnapshot>(), hasLength(1));
  });

  test('an event emitter starts on a Play edge with Volume as its gain and its '
      'other floats as parameters; Play false stops it', () async {
    manifest([
      {
        'name': 'audio_event_emitter_Amb',
        'kind': 'other',
        'skeleton': null,
        'keys': {
          'Sound Event Emitter - Event Name': eventName('dddd000000000001'),
          'Foo': 0.7,
        },
        'props': ['module_soundevent_emitter.prop'],
      },
    ]);
    fx.chore(
      'e.chore',
      chore(
        'e.chore',
        3,
        [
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
              kv('float', 'Sound Event Emitter - Volume', [sample(0, 0.25)]),
            ],
          ),
        ],
        [
          ('audio_event_emitter_Amb', [0]),
        ],
      ),
    );
    final (rt, b, r) = setup();
    rt.playChore('e.chore');
    await run(rt, b, 1);
    final (at, s as StartEvent) = r.log.firstWhere((e) => e.$2 is StartEvent);
    expect(s.path, 'event:/amb');
    expect(at, closeTo(0.5, 2 / 60 + 1e-9));
    expect(r.of<SetVolume>().first.volume, closeTo(0.25, 1e-9));
    expect(r.of<SetParameter>().single.name, 'Foo');
    await run(rt, b, 1);
    expect(r.of<StopChannel>(), hasLength(1));
  });

  test('modules of agents not in an open scene play nothing; the scene '
      'opening starts them, closing stops them', () async {
    manifest([
      {
        'name': 'audio_music_interface_menu',
        'kind': 'other',
        'skeleton': null,
        'keys': {
          'Sound Music - Event Name': eventName('dddd000000000002'),
          'Sound Music - Play': true,
        },
        'props': ['module_sound_music_interface.prop'],
      },
    ]);
    var live = false;
    final rt = Runtime(SliceIndex(fx.path));
    final r = Recorder();
    final b = AudioBridge(
      rt,
      banks(),
      r,
      symbols: symbols,
      agentLive: (_) => live,
    );
    await run(rt, b, 0.5);
    expect(r.of<StartEvent>(), isEmpty);
    live = true;
    await run(rt, b, 0.5);
    expect(r.of<StartEvent>().single.path, 'event:/music/a');
    live = false;
    await run(rt, b, 0.5);
    expect(r.of<StopChannel>(), hasLength(1));
  });

  test('music: Play + Event Name start from 0 with the music Volume and the '
      'agent floats as parameters; a new event stops the old one', () async {
    manifest([
      {
        'name': 'audio_music_interface_x',
        'kind': 'other',
        'skeleton': null,
        'keys': {
          'Sound Music - Event Name': eventName('dddd000000000002'),
          'Sound Music - Play': true,
          'Sound Music - Volume': 0.5,
          symbolOf('track 1 vol'): 1.0,
        },
        'props': ['module_sound_music_interface.prop'],
      },
    ]);
    fx.chore(
      'm.chore',
      chore(
        'm.chore',
        3,
        [
          resource(
            resName: '5555000000000002',
            agentResource: true,
            flags: 0x8,
            values: [
              kv('SoundEventName<0>', 'Sound Music - Event Name', [
                sample(0, eventName('dddd000000000002'), 1),
                sample(1, eventName('dddd000000000003'), 1),
              ]),
            ],
          ),
        ],
        [
          ('audio_music_interface_x', [0]),
        ],
      ),
    );
    final (rt, b, r) = setup();
    rt.playChore('m.chore');
    await run(rt, b, 2);
    expect(r.of<StartEvent>().map((s) => (s.path, s.seek)), [
      ('event:/music/a', 0.0),
      ('event:/music/b', 0.0),
    ]);
    expect(r.of<SetVolume>().first.volume, closeTo(0.5, 1e-9));
    expect(
      r.of<SetParameter>().where((p) => p.name == 'track 1 vol').first.value,
      1.0,
    );
    expect(r.of<StopChannel>().single.id, r.of<StartEvent>().first.id);
  });

  test('ambience: Play + Definition start each context on its first timer; '
      'Volume is the gain', () async {
    fx.json('json/ambience/x.ambience.json', {
      'root': {
        'mEvents': [
          {
            'mEventname': eventName('dddd000000000001'),
            'mPlayChance': 100.0,
            'mSilentTimeRange': {'min': 10.0, 'max': 15.0},
            'mPlayTimeRange': {'min': 10.0, 'max': 15.0},
            'mVolumeRangedB': {'min': 0.0, 'max': 0.0},
            'mVolumeFadeTimeRange': {'min': 0.0, 'max': 0.0},
          },
        ],
      },
    });
    manifest([
      {
        'name': 'audio_ambience_interface_x',
        'kind': 'other',
        'skeleton': null,
        'keys': {
          'Sound Ambience - Play': true,
          'Sound Ambience - Definition': {
            r'$handle': '1',
            'file': 'x.ambience',
          },
          'Sound Ambience - Volume': 0.5,
        },
        'props': ['module_sound_ambience_interface.prop'],
      },
    ]);
    final (rt, b, r) = setup();
    await run(rt, b, 0.5);
    expect(r.of<StartEvent>().single.path, 'event:/amb');
    expect(r.of<SetVolume>().first.volume, closeTo(0.5, 1e-9));
  });

  test('reverb: the interface snapshot plays with Intensity = 100 × Sound '
      'Reverb - Intensity', () async {
    manifest([
      {
        'name': 'audio_reverb_interface_x',
        'kind': 'other',
        'skeleton': null,
        'keys': {
          'Sound Reverb - Snapshot': eventName('eeee000000000001'),
          'Sound Reverb - Intensity': 0.3,
        },
        'props': ['module_sound_reverb_interface.prop'],
      },
    ]);
    final (rt, b, r) = setup();
    await run(rt, b, 0.2);
    expect(r.of<StartSnapshot>().single.path, 'snapshot:/Room');
    expect(r.of<SetSnapshotParameter>().first.value, closeTo(30, 1e-6));
  });

  test('a snapshot emitter whose scene sets its event starts with Intensity '
      '= 100 × Sound Snapshot - Intensity; one that is Active with no event '
      'is a problem naming the agent (3d review C1)', () async {
    manifest([
      {
        'name': 'audio_snapshot_Eq',
        'kind': 'other',
        'skeleton': null,
        'keys': {
          'Sound Snapshot - Snapshot Event': eventName('eeee000000000001'),
          'Sound Snapshot - Active': true,
          'Sound Snapshot - Intensity': 1.0,
        },
        'props': ['module_soundsnapshot.prop'],
      },
      {
        'name': 'audio_snapshot_Empty',
        'kind': 'other',
        'skeleton': null,
        'keys': {'Sound Snapshot - Active': true},
        'props': ['module_soundsnapshot.prop'],
      },
    ]);
    final (rt, b, r) = setup();
    await run(rt, b, 0.2);
    expect(r.of<StartSnapshot>().single.path, 'snapshot:/Room');
    expect(r.of<SetSnapshotParameter>().first.value, closeTo(100, 1e-6));
    expect(
      b.problems.where((p) => p.contains('audio_snapshot_Empty')),
      hasLength(1),
    );
  });

  test('an unresolved event is a problem named once, never an error', () async {
    manifest(const []);
    fx.chore(
      'u.chore',
      chore(
        'u.chore',
        3,
        [
          resource(
            resName: 'ffff000000000009',
            typeCrc: TypeCrc.soundEvent,
            resLength: 0.5,
            blocks: [(0.2, 0.7), (1.0, 1.5)],
          ),
        ],
        [
          ('sfx', [0]),
        ],
      ),
    );
    final (rt, b, r) = setup();
    rt.playChore('u.chore');
    await run(rt, b, 2);
    expect(r.log, isEmpty);
    expect(
      b.problems.where((p) => p.contains('ffff000000000009')),
      hasLength(1),
    );
  });
}
