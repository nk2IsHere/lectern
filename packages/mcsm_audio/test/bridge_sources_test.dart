// The audio bridge's module sources: event and snapshot emitters, music
// and ambience interfaces.
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

import 'support/bridge_fixture.dart';

void main() {
  useSliceFixture();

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

  // FadeOut(Fade Time, linear) on the old track's controller: its volume falls
  // with the contribution to 0, then the channel stops.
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

  test('a snapshot emitter whose scene sets its event starts with Intensity '
      '= 100 × Sound Snapshot - Intensity; one that is Active with no event '
      'is a problem naming the agent', () async {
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

  test('an event emitter that plays with the empty event name (a zero GUID, '
      'as the data names no event) starts nothing and is no problem', () async {
    manifest([
      {
        'name': 'fx_fireBlockFlames01',
        'kind': 'other',
        'skeleton': null,
        'keys': {
          'Sound Event Emitter - Event Name': eventName('0000000000000000'),
          'Sound Event Emitter - Play': true,
        },
        'props': ['module_soundevent_emitter.prop'],
      },
    ]);
    final (rt, b, r) = setup();
    await run(rt, b, 0.2);
    expect(r.of<StartEvent>(), isEmpty);
    expect(b.problems, isEmpty);
  });
}
