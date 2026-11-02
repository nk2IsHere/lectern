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

/// The host's scenes for the pause rules (REPORT-pause-audio): agent →
/// scene, time scales, the bottom scene.
class FakeScenes implements AudioScenes {
  final of = <String, String>{};
  final scale = <String, double>{};
  @override
  String? bottom;
  @override
  String? sceneOf(String agent) => of[agent];
  @override
  double timeScale(String scene) => scale[scene] ?? 1;
  final drift = <String>{};
  @override
  bool drifting(String scene) => drift.contains(scene);
  @override
  String? camera;
}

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
    'dddd000000000004': 'event:/torch',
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
        event(
          'event:/torch',
          placements: [placed(single('a'), start: 0, length: 48000)],
          // FMOD_STUDIO_PARAMETER_TYPE 1: automatic distance.
          parameters: [
            {...parameter('Distance', maximum: 20), 'type': 1},
          ],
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
    // PlayerChoice.lua OnLogicReady: male Jesse (Player Choice 4) → 1.
    rt.properties('logic_game')['logic_genderSFX'] = 1.0;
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
    expect(params, {'Pan': 0.25, 'logic_genderSFX': 1.0});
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

  test('a nested chore\'s voice waits for its resource in the parent: '
      'played after the frame\'s chore update, it starts with its block, not '
      'with the parent (EXE: Ep104 fightOutro_1 → fightOutro_4)', () async {
    manifest(const []);
    final inner = chore(
      'inner.chore',
      1.5,
      [
        resource(
          resName: 'bbbb000000000007',
          typeCrc: TypeCrc.languageRes,
          resLength: 1.5,
          blocks: [(0, 1.5)],
          values: [
            kv('float', 'contribution', [sample(0, 0), sample(0, 1)]),
          ],
        ),
      ],
      [
        ('Jesse', [0]),
      ],
    );
    fx.chore(
      'outer.chore',
      chore(
        'outer.chore',
        4,
        [
          resource(
            resName: '2222222222222222',
            typeCrc: TypeCrc.chore,
            resLength: 1.5,
            embedded: true,
            embeddedChore: inner,
            values: [
              kv('float', 'Time', [sample(2, 0), sample(3.5, 1)]),
              kv('float', 'contribution', [
                sample(2, 0),
                sample(2, 1),
                sample(3.5, 1),
                sample(3.5, 0),
              ]),
            ],
          ),
        ],
        [
          ('Jesse', [0]),
        ],
      ),
    );
    final (rt, b, r) = setup();
    await run(rt, b, 0.5);
    // Played between the frame's chore update and the sound update (a
    // dialog's chore at step 10).
    rt.playChore('outer.chore');
    b.update();
    expect(r.of<StartEvent>(), isEmpty);
    await run(rt, b, 1.9);
    expect(r.of<StartEvent>(), isEmpty);
    await run(rt, b, 0.2);
    expect(r.of<StartEvent>().single.voice, '7.mp3');
  });

  test('a chore sound\'s volume takes its controller\'s sound volume '
      '(ControllerSetSoundVolume, rc +0x24 in 0x9d7110): GameDialog\'s '
      'cross-fade clone at 0 is silent', () async {
    manifest(const []);
    for (final f in ['m.chore', 'h.chore']) {
      fx.chore(
        f,
        chore(
          f,
          2,
          [
            resource(
              resName: 'aaaa000000000001',
              typeCrc: TypeCrc.soundEvent,
              resLength: 1,
              blocks: [(0.5, 1.5)],
              values: const [],
            ),
          ],
          [
            ('sfx', [0]),
          ],
        ),
      );
    }
    final (rt, b, r) = setup();
    // Dialog_TransitionToTime (GameDialog.lua): ChorePlay the dialog's chore,
    // then ControllerSetSoundVolume(clone, 0).
    rt.playChore('m.chore').controller.ownSoundVolume = 0;
    rt.playChore('h.chore').controller.ownSoundVolume = 0.5;
    await run(rt, b, 1);
    final starts = r.of<StartEvent>().toList();
    expect(starts, hasLength(2));
    final vol = {for (final v in r.of<SetVolume>()) v.id: v.volume};
    expect(vol[starts[0].id], 0);
    expect(vol[starts[1].id], closeTo(0.5, 1e-9));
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

  // 0x78dcc0 / 0x9d6940: the listener is the listener interface's Listener
  // Agent (no camera here); the emitter sounds at its agent's position,
  // relative to the listener's frame (x along forward × up: +x is left).
  // A player origin moves it to the origin's distance along the
  // listener's direction to it (0x7a63c0).
  for (final origin in [false, true]) {
    test('a 3D emitter is placed relative to the listener'
        '${origin ? ' and moved by the player origin' : ''}', () async {
      manifest([
        {
          'name': 'torch',
          'kind': 'other',
          'skeleton': null,
          'translation': [3, 0, 0],
          'keys': {
            'Sound Event Emitter - Event Name': eventName('dddd000000000004'),
            'Sound Event Emitter - Play': true,
          },
          'props': ['module_soundevent_emitter.prop'],
        },
        {
          'name': 'ear',
          'kind': 'other',
          'skeleton': null,
          'translation': [0, 0, 0],
        },
        {
          'name': 'feet',
          'kind': 'other',
          'skeleton': null,
          'translation': [0, 0, 6],
        },
        {
          'name': 'audio_listener_interface_adv_x',
          'kind': 'other',
          'skeleton': null,
          'keys': {
            'Sound Listener - Listener Agent': 'ear',
            if (origin) 'Sound Listener - Player Origin': 'feet',
          },
          'props': ['module_sound_listener_interface.prop'],
        },
      ]);
      final (rt, b, r) = setup();
      await run(rt, b, 0.1);
      final s = r.of<StartEvent>().single;
      expect(s.path, 'event:/torch');
      final p = r.of<SetSpatial>().last;
      expect(p.id, s.id);
      expect(p.azimuth, closeTo(-90, 1e-9));
      expect(p.distance, closeTo(origin ? 6.7082039 : 3, 1e-6));
      // Sent once: nothing moves.
      expect(r.of<SetSpatial>(), hasLength(1));
    });
  }

  // 0x78dcc0: with no listener agent the listener is the bottom scene's
  // camera (Scene::GetCamera), which a game host names (an episode's
  // runtime camera director follows none); it moves with the camera.
  test(
    'the listener is the host scene\'s camera and follows a camera change',
    () async {
      manifest([
        {
          'name': 'torch',
          'kind': 'other',
          'skeleton': null,
          'translation': [3, 0, 0],
          'keys': {
            'Sound Event Emitter - Event Name': eventName('dddd000000000004'),
            'Sound Event Emitter - Play': true,
          },
          'props': ['module_soundevent_emitter.prop'],
        },
        {
          'name': 'cam_walk',
          'kind': 'camera',
          'skeleton': null,
          'translation': [0, 0, -4],
        },
        {
          'name': 'cam_close',
          'kind': 'camera',
          'skeleton': null,
          'translation': [3, 0, -2],
        },
      ]);
      final rt = Runtime(SliceIndex(fx.path));
      final r = Recorder();
      final sc = FakeScenes()..camera = 'cam_walk';
      final b = AudioBridge(rt, banks(), r, symbols: symbols, scenes: sc);
      await run(rt, b, 0.1);
      expect(r.of<SetSpatial>().last.distance, closeTo(5, 1e-6));
      sc.camera = 'cam_close';
      await run(rt, b, 0.1);
      expect(r.of<SetSpatial>().last.distance, closeTo(2, 1e-6));
    },
  );

  // Footsteps2 (0x804940 → 0x8046a0): the game queues a footstep; the
  // bridge plays its bank's event once at the foot's position with the
  // module's volume and never stops it (the handle is dropped).
  test('a footstep plays its event once at the foot with its volume', () async {
    manifest([
      {
        'name': 'ear',
        'kind': 'other',
        'skeleton': null,
        'translation': [0, 0, 0],
      },
      {
        'name': 'audio_listener_interface_adv_x',
        'kind': 'other',
        'skeleton': null,
        'keys': {'Sound Listener - Listener Agent': 'ear'},
        'props': ['module_sound_listener_interface.prop'],
      },
    ]);
    final (rt, b, r) = setup();
    await run(rt, b, 0.05);
    rt.footsteps.add(
      const FootstepSound('Jesse', 'adv_x', 'dddd000000000004', [3, 0, 0], 0.5),
    );
    b.update();
    expect(rt.footsteps, isEmpty);
    final s = r.of<StartEvent>().single;
    expect(s.path, 'event:/torch');
    expect(r.of<SetVolume>().single.volume, 0.5);
    final p = r.of<SetSpatial>().single;
    expect(p.id, s.id);
    expect(p.azimuth, closeTo(-90, 1e-9));
    expect(p.distance, closeTo(3, 1e-9));
    await run(rt, b, 1);
    expect(r.of<StartEvent>(), hasLength(1));
    expect(r.of<StopChannel>(), isEmpty);
  });

  test('modules of agents not in an open scene play nothing; the scene '
      'opening starts them; closing leaves music an orphan (Don\'t Drift '
      'false, REPORT-pause-audio)', () async {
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
    expect(r.of<StopChannel>(), isEmpty);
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

  // FadeOut(Fade Time, linear) on the old track's controller (0x5fd110,
  // step 0x5fd520): its volume falls with the contribution to 0, then the
  // channel stops.
  test('music: with a Fade Time the old track fades out linearly, then '
      'stops', () async {
    manifest([
      {
        'name': 'audio_music_interface_x',
        'kind': 'other',
        'skeleton': null,
        'keys': {
          'Sound Music - Event Name': eventName('dddd000000000002'),
          'Sound Music - Play': true,
          'Sound Music - Volume': 0.5,
          'Sound Music - Fade Time': 0.5,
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
    await run(rt, b, 1.25);
    final a = r.of<StartEvent>().first.id;
    expect(r.of<StopChannel>(), isEmpty);
    // A quarter second into the half-second fade: half the volume.
    final mid = r.log
        .where((e) => e.$2 is SetVolume && (e.$2 as SetVolume).id == a)
        .last;
    expect((mid.$2 as SetVolume).volume, closeTo(0.25, 0.02));
    await run(rt, b, 0.5);
    expect(r.of<StopChannel>().single.id, a);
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

  test('reverb: an episode has a reverb interface per scene and only the '
      'bottom scene\'s plays (0x791b60 reads the bottom scene\'s +0x3c8); a '
      'new bottom scene swaps the snapshot', () async {
    Map<String, Object?> verb(String name, String sym) => {
      'name': name,
      'kind': 'other',
      'skeleton': null,
      'keys': {'Sound Reverb - Snapshot': eventName(sym)},
      'props': ['module_sound_reverb_interface.prop'],
    };
    manifest([
      verb('audio_reverb_interface_a', 'eeee000000000001'),
      verb('audio_reverb_interface_b', 'eeee000000000002'),
    ]);
    final rt = Runtime(SliceIndex(fx.path));
    final r = Recorder();
    final sc = FakeScenes()
      ..of['audio_reverb_interface_a'] = 'adv_a.scene'
      ..of['audio_reverb_interface_b'] = 'adv_b.scene'
      ..bottom = 'adv_b.scene';
    final b = AudioBridge(
      rt,
      banks(),
      r,
      symbols: {...symbols, 'eeee000000000002': 'snapshot:/Verb'},
      scenes: sc,
    );
    await run(rt, b, 0.2);
    expect([for (final s in r.of<StartSnapshot>()) s.path], ['snapshot:/Verb']);
    sc.bottom = 'adv_a.scene';
    await run(rt, b, 0.2);
    expect(
      [for (final s in r.of<StartSnapshot>()) s.path],
      ['snapshot:/Verb', 'snapshot:/Room'],
    );
    expect(r.of<StopSnapshot>(), hasLength(1));
    // No reverb interface in the bottom scene: none plays.
    sc.bottom = 'ui_menu.scene';
    await run(rt, b, 0.2);
    expect(r.of<StopSnapshot>(), hasLength(2));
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

  group('pause (REPORT-pause-audio)', () {
    Map<String, Object?> music(String name, String sym) => {
      'name': name,
      'kind': 'other',
      'skeleton': null,
      'keys': {
        'Sound Music - Event Name': eventName(sym),
        'Sound Music - Play': true,
      },
      'props': ['module_sound_music_interface.prop'],
    };

    (Runtime, AudioBridge, Recorder, FakeScenes, Map<String, bool>)
    pauseSetup() {
      final rt = Runtime(SliceIndex(fx.path));
      final r = Recorder();
      final sc = FakeScenes();
      final live = <String, bool>{};
      final b = AudioBridge(
        rt,
        banks(),
        r,
        symbols: symbols,
        scenes: sc,
        agentLive: (a) => live[a] ?? true,
      );
      return (rt, b, r, sc, live);
    }

    List<(int, bool)> paused(Recorder r) => [
      for (final p in r.of<SetPaused>()) (p.id, p.paused),
    ];

    test('the bottom scene\'s music pauses at time scale 0 and resumes in '
        'place (no stop, no restart)', () async {
      manifest([music('audio_music_interface_x', 'dddd000000000002')]);
      final (rt, b, r, sc, _) = pauseSetup();
      sc
        ..of['audio_music_interface_x'] = 'adv_x.scene'
        ..bottom = 'adv_x.scene';
      await run(rt, b, 0.2);
      final id = r.of<StartEvent>().single.id;
      sc.scale['adv_x.scene'] = 0;
      await run(rt, b, 0.2);
      sc.scale['adv_x.scene'] = 1;
      await run(rt, b, 0.2);
      expect(paused(r), [(id, true), (id, false)]);
      expect(r.of<StartEvent>(), hasLength(1));
      expect(r.of<StopChannel>(), isEmpty);
    });

    test('music of a scene that is not the bottom scene pauses; the bottom '
        'scene\'s plays', () async {
      manifest([
        music('audio_music_interface_x', 'dddd000000000002'),
        music('audio_music_interface_menu', 'dddd000000000003'),
      ]);
      final (rt, b, r, sc, live) = pauseSetup();
      sc
        ..of['audio_music_interface_x'] = 'adv_x.scene'
        ..of['audio_music_interface_menu'] = 'ui_bg.scene'
        ..bottom = 'adv_x.scene';
      live['audio_music_interface_menu'] = false;
      await run(rt, b, 0.2);
      final x = r.of<StartEvent>().single.id;
      // The menu: the treehouse paused and hidden, the music scene bottom.
      sc
        ..scale['adv_x.scene'] = 0
        ..bottom = 'ui_bg.scene';
      live['audio_music_interface_menu'] = true;
      await run(rt, b, 0.2);
      final menu = r.of<StartEvent>().last.id;
      expect(r.of<StartEvent>().last.path, 'event:/music/b');
      expect(paused(r), [(x, true)]);
      // Closed: the menu music's scene goes; the treehouse resumes.
      sc
        ..scale['adv_x.scene'] = 1
        ..bottom = 'adv_x.scene';
      await run(rt, b, 0.2);
      expect(paused(r), unorderedEquals([(x, true), (menu, true), (x, false)]));
      live['audio_music_interface_menu'] = false;
      await run(rt, b, 0.2);
      // Don't Drift false: an orphan, not stopped.
      expect(r.of<StopChannel>(), isEmpty);
      // Reopened: the same event adopts the orphan and resumes it.
      sc
        ..scale['adv_x.scene'] = 0
        ..bottom = 'ui_bg.scene';
      live['audio_music_interface_menu'] = true;
      await run(rt, b, 0.2);
      expect(r.of<StartEvent>(), hasLength(2));
      expect(paused(r).last, (menu, false));
    });

    // Episode M0 (Task 3): an episode slice's scenes share agent names; a
    // module is its scene's entry, live while that scene is open.
    test('same-named music of two scenes: the next scene adopts the same '
        'event, and a different event stops the orphan', () async {
      Map<String, Object?> tagged(String scene, String sym) => {
        ...music('music', sym),
        'scene': scene,
      };
      manifest([
        tagged('a.scene', 'dddd000000000002'),
        tagged('b.scene', 'dddd000000000002'),
        tagged('c.scene', 'dddd000000000003'),
      ]);
      final rt = Runtime(SliceIndex(fx.path));
      final r = Recorder();
      var open = 'a.scene';
      final b = AudioBridge(
        rt,
        banks(),
        r,
        symbols: symbols,
        entryLive: (e) => e.scene == open,
      );
      await run(rt, b, 0.2);
      expect(r.of<StartEvent>().single.path, 'event:/music/a');
      open = 'b.scene';
      await run(rt, b, 0.2);
      // Adopted: no new channel, nothing stopped.
      expect(r.of<StartEvent>(), hasLength(1));
      expect(r.of<StopChannel>(), isEmpty);
      open = 'c.scene';
      await run(rt, b, 0.2);
      expect(r.of<StartEvent>().last.path, 'event:/music/b');
      expect(r.of<StopChannel>(), hasLength(1));
    });

    // R6: a drifting scene's track keeps playing when its scene isn't the
    // bottom one (REPORT-pause-audio §1, +0x3c).
    test('a drifting scene\'s music keeps playing off the bottom', () async {
      manifest([music('audio_music_interface_x', 'dddd000000000002')]);
      final (rt, b, r, sc, _) = pauseSetup();
      sc
        ..of['audio_music_interface_x'] = 'adv_x.scene'
        ..bottom = 'adv_x.scene';
      await run(rt, b, 0.2);
      sc
        ..drift.add('adv_x.scene')
        ..bottom = 'adv_y.scene';
      await run(rt, b, 0.2);
      expect(paused(r), isEmpty);
    });

    test('a new music channel stops the orphans', () async {
      manifest([
        music('audio_music_interface_menu', 'dddd000000000003'),
        music('audio_music_interface_y', 'dddd000000000002'),
      ]);
      final (rt, b, r, sc, live) = pauseSetup();
      live['audio_music_interface_y'] = false;
      await run(rt, b, 0.2);
      final menu = r.of<StartEvent>().single.id;
      live['audio_music_interface_menu'] = false;
      await run(rt, b, 0.2);
      expect(r.of<StopChannel>(), isEmpty);
      live['audio_music_interface_y'] = true;
      await run(rt, b, 0.2);
      expect(r.of<StopChannel>().single.id, menu);
    });

    // 0x799085–0x7990d8 with FadeOut (0x5fd110): an orphan left with a
    // Fade Time fades over it (its own, read when it was left), then stops.
    test('a new music channel fades an orphan over its own Fade Time, then '
        'stops it', () async {
      manifest([
        {
          ...music('audio_music_interface_menu', 'dddd000000000003'),
          'keys': {
            'Sound Music - Event Name': eventName('dddd000000000003'),
            'Sound Music - Play': true,
            'Sound Music - Fade Time': 1.0,
          },
        },
        music('audio_music_interface_y', 'dddd000000000002'),
      ]);
      final (rt, b, r, sc, live) = pauseSetup();
      live['audio_music_interface_y'] = false;
      // Past its own one-second fade-in (0x78ea48).
      await run(rt, b, 1.2);
      final menu = r.of<StartEvent>().single.id;
      live['audio_music_interface_menu'] = false;
      await run(rt, b, 0.2);
      live['audio_music_interface_y'] = true;
      await run(rt, b, 0.5);
      // Half way through the one-second fade: about half the volume.
      expect(r.of<StopChannel>(), isEmpty);
      final v = r.log
          .where((e) => e.$2 is SetVolume && (e.$2 as SetVolume).id == menu)
          .last;
      expect((v.$2 as SetVolume).volume, closeTo(0.5, 0.05));
      await run(rt, b, 0.6);
      expect(r.of<StopChannel>().single.id, menu);
    });

    // 0x78ea29–0x78ea48: a new channel's controller fades in over the
    // track's Fade Time (FadeIn 0x5fd080), else plays at once.
    test('a new music channel fades in over its Fade Time', () async {
      manifest([
        {
          ...music('audio_music_interface_y', 'dddd000000000002'),
          'keys': {
            'Sound Music - Event Name': eventName('dddd000000000002'),
            'Sound Music - Play': true,
            'Sound Music - Volume': 0.5,
            'Sound Music - Fade Time': 1.0,
          },
        },
      ]);
      final (rt, b, r, sc, live) = pauseSetup();
      await run(rt, b, 0.5);
      final id = r.of<StartEvent>().single.id;
      double last() =>
          (r.log
                      .where(
                        (e) =>
                            e.$2 is SetVolume && (e.$2 as SetVolume).id == id,
                      )
                      .last
                      .$2
                  as SetVolume)
              .volume;
      final first =
          r.log
                  .firstWhere(
                    (e) => e.$2 is SetVolume && (e.$2 as SetVolume).id == id,
                  )
                  .$2
              as SetVolume;
      expect(first.volume, 0);
      // Half way: about half of the track's 0.5.
      expect(last(), closeTo(0.25, 0.03));
      await run(rt, b, 0.7);
      expect(last(), 0.5);
    });

    test('ambience pauses with its scene; its timers freeze', () async {
      fx.json('json/ambience/x.ambience.json', {
        'root': {
          'mEvents': [
            {
              'mEventname': eventName('dddd000000000001'),
              'mPlayChance': 100.0,
              'mSilentTimeRange': {'min': 0.3, 'max': 0.3},
              'mPlayTimeRange': {'min': 0.3, 'max': 0.3},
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
          },
          'props': ['module_sound_ambience_interface.prop'],
        },
      ]);
      final (rt, b, r, sc, _) = pauseSetup();
      sc
        ..of['audio_ambience_interface_x'] = 'adv_x.scene'
        ..bottom = 'adv_x.scene';
      await run(rt, b, 0.1);
      final id = r.of<StartEvent>().single.id;
      sc.scale['adv_x.scene'] = 0;
      await run(rt, b, 2);
      // Frozen: the 0.3 s play time hasn't run out (no stop, no restart).
      expect(r.of<StopChannel>(), isEmpty);
      expect(paused(r), [(id, true)]);
      sc.scale['adv_x.scene'] = 1;
      await run(rt, b, 0.1);
      expect(paused(r), [(id, true), (id, false)]);
      expect(r.of<StopChannel>(), isEmpty);
    });

    test('an event emitter pauses below scene time scale 0.01, whatever the '
        'bottom scene', () async {
      manifest([
        {
          'name': 'audio_event_emitter_Amb',
          'kind': 'other',
          'skeleton': null,
          'keys': {
            'Sound Event Emitter - Event Name': eventName('dddd000000000001'),
            'Sound Event Emitter - Play': true,
            'Sound Event Emitter - Event is Looping': true,
          },
          'props': ['module_soundevent_emitter.prop'],
        },
      ]);
      final (rt, b, r, sc, _) = pauseSetup();
      sc
        ..of['audio_event_emitter_Amb'] = 'adv_x.scene'
        ..bottom = 'ui_bg.scene';
      await run(rt, b, 0.1);
      final id = r.of<StartEvent>().single.id;
      expect(paused(r), isEmpty);
      sc.scale['adv_x.scene'] = 0;
      await run(rt, b, 0.1);
      sc.scale['adv_x.scene'] = 1;
      await run(rt, b, 0.1);
      expect(paused(r), [(id, true), (id, false)]);
    });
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
