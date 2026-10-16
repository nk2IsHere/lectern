import 'dart:math' as math;
import 'dart:typed_data';

import 'package:test/test.dart';

import 'support/event_json.dart';

/// An event instrument playing [nested] (an event JSON without a path).
Map<String, Object?> eventInstrument(
  Map<String, Object?> nested, {
  double volume = 0,
  double pitch = 0,
  double delayMs = 0,
  double chance = 100,
}) => {
  'guid': 'ei-${nested['guid']}',
  'kind': 'event',
  'volume': volume,
  'pitch': pitch,
  'loopCount': 0,
  'flags': 0,
  'triggerChancePercent': chance,
  'triggerDelayMin': delayMs,
  'triggerDelayMax': delayMs,
  'output': {'bus': master, 'channelLayout': 0, 'channelMask': 0},
  'properties': <Object?>[],
  'snapshotIntensity': 100.0,
  'event': {...nested, 'kind': 'nested', 'path': null},
  'parameterStubs': <Object?>[],
};

Map<String, Object?> scatterer(
  Map<String, Object?> entry, {
  double interval = 0.5,
  int maxPolyphony = 16,
  int count = 0,
}) => {
  'guid': 'sc-${entry['guid']}',
  'kind': 'scatterer',
  'volume': 0.0,
  'pitch': 0.0,
  'loopCount': 0,
  'flags': 0,
  'output': {'bus': master, 'channelLayout': 0, 'channelMask': 0},
  'properties': <Object?>[],
  'playlist': {
    'playMode': 0,
    'selectionMode': 1,
    'entries': [
      {'weight': 1.0, 'instrument': entry},
    ],
  },
  'maxSpawnPolyphony': maxPolyphony,
  'spawnCount': count,
  'spawnIntervalMin': interval,
  'spawnIntervalMax': interval,
};

Map<String, Object?> random(double lo, double hi) => {
  'type': 'random',
  'minimum': lo,
  'maximum': hi,
};

/// Onsets (frames) where the left channel goes from silence to sound.
List<int> onsets(List<double> l) => [
  for (var i = 0; i < l.length; i++)
    if (l[i] != 0 && (i == 0 || l[i - 1] == 0)) i,
];

void main() {
  group('event instruments', () {
    test('a nested event plays into the instrument\'s bus from the '
        'instrument\'s start', () {
      final nested = event(
        'nested',
        placements: [placed(single('a'), start: 0, length: 4800)],
      );
      final p = player(
        [
          event(
            'event:/outer',
            placements: [
              placed(
                eventInstrument(nested),
                start: 1000,
                length: 4800,
                timelocked: false,
              ),
            ],
          ),
        ],
        {'a': constant(0.5, 4800)},
      );
      final l = renderLeft(p.start('event:/outer')!, 8000);
      expect(l.sublist(0, 1000).every((v) => v == 0), isTrue);
      expect(l[1000], closeTo(0.5, 1e-6));
      expect(l[5799], closeTo(0.5, 1e-6));
      expect(l[5800], 0);
      expect(p.problems, isEmpty);
    });

    test('its pitch plays the nested event faster (one octave: twice the '
        'speed, half the length)', () {
      final nested = event(
        'nested',
        placements: [placed(single('r'), start: 0, length: 4800)],
      );
      final p = player(
        [
          event(
            'event:/up',
            placements: [
              placed(
                eventInstrument(nested, pitch: 12),
                start: 0,
                length: 4800,
                timelocked: false,
              ),
            ],
          ),
        ],
        {'r': ramp(4800)},
      );
      final l = renderLeft(p.start('event:/up')!, 4800);
      expect(l[100], closeTo(200 / 4800, 1e-3));
      expect(l[2500], 0);
    });

    test('trigger delay (ms) and trigger chance', () {
      Map<String, Object?> outer(String path, Map<String, Object?> inst) =>
          event(
            path,
            placements: [
              placed(inst, start: 0, length: 4800, timelocked: false),
            ],
          );
      final p = player(
        [
          outer('event:/late', {
            ...single('a'), 'triggerDelayMin': 250.0, //
            'triggerDelayMax': 250.0,
          }),
          outer('event:/never', {...single('a'), 'triggerChancePercent': 0.0}),
        ],
        {'a': constant(0.5, 4800)},
      );
      expect(onsets(renderLeft(p.start('event:/late')!, 24000)), [12000]);
      expect(
        renderLeft(p.start('event:/never')!, 9600).every((v) => v == 0),
        isTrue,
      );
    });
  });

  group('scatterers', () {
    test('spawn their entry at once, then every interval while triggered', () {
      final p = player(
        [
          event(
            'event:/scatter',
            placements: [
              placed(
                scatterer(single('c', frames: 100), interval: 0.25),
                start: 0,
                length: 30000,
                timelocked: false,
              ),
            ],
          ),
        ],
        {'c': constant(0.5, 100)},
      );
      final l = renderLeft(p.start('event:/scatter')!, 48000);
      expect(onsets(l), [0, 12000, 24000]);
    });

    test('keep at most maxSpawnPolyphony spawned sounds alive', () {
      final p = player(
        [
          event(
            'event:/poly',
            placements: [
              placed(
                scatterer(
                  single('c', frames: 20000),
                  interval: 0.25,
                  maxPolyphony: 1,
                ),
                start: 0,
                length: 48000,
                timelocked: false,
              ),
            ],
          ),
        ],
        {'c': constant(0.5, 20000)},
      );
      final l = renderLeft(p.start('event:/poly')!, 48000);
      // 12000 is skipped (the first still plays); 24000 spawns.
      expect(onsets(l), [0, 24000]);
    });

    test('a spawn with a 3D offset pans by its direction and drops to '
        '0.5/distance', () {
      final entry = multi(
        [single('m')],
        properties: [
          prop(
            5,
            mapping: [
              [0, -180],
              [1, 180],
            ],
            modulators: [random(25, 25)],
          ),
          prop(
            6,
            mapping: [
              [0, -90],
              [1, 90],
            ],
            modulators: [random(0, 0)],
          ),
        ],
      )..['offset3dDistance'] = 4.0;
      final p = player(
        [
          event(
            'event:/pan',
            placements: [
              placed(
                scatterer(entry, interval: 10),
                start: 0,
                length: 4800,
                timelocked: false,
              ),
            ],
          ),
        ],
        {'m': constant(1, 4800, mono: true)},
      );
      final i = p.start('event:/pan')!;
      final buf = Float32List(2048);
      i.render(buf, 1024);
      // 90° to the right: all in R, at 0.5/4.
      expect(buf[200], closeTo(0, 1e-6));
      expect(buf[201], closeTo(0.125, 1e-6));
    });
  });

  group('master modulators', () {
    final ahdsr = {
      'type': 'ahdsr', 'initial': -42.0, 'peak': 0.0, 'sustain': 0.0, //
      'attack': 0.5, 'hold': 0.0, 'decay': 0.0, 'release': 0.25,
    };

    test('an AHDSR on the master volume fades in over its attack (UI units '
        'through the fader map) and out over its release on stop', () {
      final p = player(
        [
          event(
            'event:/amb',
            placements: [
              placed(
                single('a', loopCount: -1),
                start: 0,
                length: 48000,
                timelocked: false,
              ),
            ],
            masterProperties: [
              prop(0, mapping: volumeMap, modulators: [ahdsr]),
            ],
          ),
        ],
        {'a': constant(0.5, 48000)},
      );
      final i = p.start('event:/amb')!;
      final l = renderLeft(i, 48000, block: 480);
      expect(l[0], lessThan(1e-3)); // −80 dB at the start
      // Halfway: UI −21 → about −21 dB.
      expect(20 * math.log(l[12000] / 0.5) / math.ln10, closeTo(-21, 1.0));
      expect(l[30000], closeTo(0.5, 1e-6));
      i.stop();
      final r = renderLeft(i, 24000, block: 480);
      expect(20 * math.log(r[6000] / 0.5) / math.ln10, closeTo(-21, 1.0));
      expect(i.isDone, isTrue);
    });

    test('a random volume modulator on the master track scales the event', () {
      final p = player(
        [
          event(
            'event:/vol',
            placements: [placed(single('a'), start: 0, length: 4800)],
            masterProperties: [
              prop(0, mapping: volumeMap, modulators: [random(-6, -6)]),
            ],
          ),
        ],
        {'a': constant(0.5, 4800)},
      );
      final l = renderLeft(p.start('event:/vol')!, 2048);
      expect(l[1500], closeTo(0.5 * math.pow(10, -6 / 20), 1e-6));
    });
  });
}
