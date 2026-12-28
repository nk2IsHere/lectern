// Shared fixtures of the audio bridge's tests: a synthetic slice per test
// with module agents, a test bank, scenes and a command recorder.
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

import 'event_json.dart';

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

/// The host's scenes for the pause rules: agent → scene, time scales, the
/// bottom scene.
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
  @override
  String? script;
}

class Recorder implements AudioSink {
  final log = <(double?, AudioCommand)>[];
  @override
  void command(AudioCommand c, {double? at}) => log.add((at, c));
  Iterable<T> of<T extends AudioCommand>() =>
      log.map((e) => e.$2).whereType<T>();
}

late SliceFixture fx;

/// A fresh slice fixture around each test of the calling file.
void useSliceFixture() {
  setUp(() => fx = SliceFixture());
  tearDown(() => fx.close());
}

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
        parameters: [parameter('LangRes Trigger'), parameter('Langs EQ High')],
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
