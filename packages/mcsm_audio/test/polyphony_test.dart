import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio/mixer.dart';
import 'package:test/test.dart';

import 'support/event_json.dart';

/// FMOD 1.06's polyphony rules (docs/formats/fmod-bank.md "Polyphony").
void main() {
  Map<String, Object?> limited(String path, int max, int behaviour) => event(
    path,
    placements: [placed(single('c', frames: 48000), start: 0, length: 48000)],
  )..addAll({'maxPolyphony': max, 'polyphonyLimitBehavior': behaviour});

  /// The player's summed left channel over [frames], with starts of [path]
  /// at the given frames (block-aligned).
  List<double> run(EventPlayer p, String path, List<int> starts, int frames) {
    final out = <double>[];
    for (var at = 0; at < frames; at += 1024) {
      if (starts.contains(at)) p.start(path);
      final o = p.render(1024)['bus:/Test'];
      for (var i = 0; i < 1024; i++) {
        out.add(o == null ? 0 : o[i * 2]);
      }
    }
    return out;
  }

  group('events', () {
    test('behaviour 2 cuts the oldest one block after the new start', () {
      final p = player(
        [limited('event:/s', 2, 2)],
        {'c': constant(0.25, 48000)},
      );
      final l = run(p, 'event:/s', [0, 2048, 4096], 12288);
      // Two play (0.5), then three for one block, then the oldest declicks.
      expect(l[3000], closeTo(0.5, 1e-6));
      expect(l[4096 + 500], closeTo(0.75, 1e-6));
      expect(l[4096 + 1024 + 32], closeTo(0.5 + 0.25 * 32 / 64, 1e-6));
      expect(l[4096 + 1024 + 64], closeTo(0.5, 1e-6));
      expect(p.instances.length, 2);
    });

    test('behaviour 0 refuses a start past the limit', () {
      final p = player(
        [limited('event:/f', 2, 0)],
        {'c': constant(0.25, 48000)},
      );
      final l = run(p, 'event:/f', [0, 2048, 4096], 8192);
      expect(l[6000], closeTo(0.5, 1e-6));
      expect(p.instances.length, 2);
    });

    test('a refused start is quiet in the engine', () {
      final e = AudioEngine(
        [
          EventBank.fromJson({
            'events': [limited('event:/f', 1, 0)],
          }, name: 'Test'),
        ],
        MixerGraph.fromJson(
          {
            'buses': [
              {
                'guid': 'm',
                'kind': 'MBUS',
                'volume': 0.0,
                'pitch': 0.0,
                'inputChannelLayout': 3,
                'effects': <Object?>[],
                'sends': <Object?>[],
                'properties': <Object?>[],
              },
            ],
          },
          paths: {'m': 'bus:/'},
        ),
        (bank, w) => constant(0.25, 48000),
      );
      e.schedule(const StartEvent(1, 'event:/f'), at: 0);
      e.schedule(const StartEvent(2, 'event:/f'), at: 0);
      e.schedule(const SetVolume(2, 0.5), at: 100);
      e.render(2048);
      expect(e.problems.where((p) => p.contains('instance')), isEmpty);
    });
  });

  group('scatterer spawns', () {
    Map<String, Object?> scatter(int behaviour) => {
      ...multi([single('c', frames: 20000)]),
      'guid': 'sc',
      'kind': 'scatterer',
      'maxSpawnPolyphony': 1,
      'spawnPolyphonyLimitBehavior': behaviour,
      'spawnCount': 0,
      'spawnIntervalMin': 0.25,
      'spawnIntervalMax': 0.25,
    };
    List<double> spawns(int behaviour) {
      final p = player(
        [
          event(
            'event:/sc',
            placements: [
              placed(
                scatter(behaviour),
                start: 0,
                length: 48000,
                timelocked: false,
              ),
            ],
          ),
        ],
        {'c': ramp(20000)},
      );
      return renderLeft(p.start('event:/sc')!, 24000);
    }

    test('behaviour 2 fades the oldest out as the new one starts', () {
      final l = spawns(2);
      // At 12000 the first (at 12000/20000 of its ramp) fades over 64
      // frames under the new one (starting at 0).
      expect(l[11999], closeTo(11999 / 20000, 1e-6));
      expect(l[12032], closeTo(12032 / 20000 * 32 / 64 + 32 / 20000, 1e-4));
      expect(l[12100], closeTo(100 / 20000, 1e-6));
    });

    test('behaviour 0 skips the new one', () {
      final l = spawns(0);
      expect(l[12100], closeTo(12100 / 20000, 1e-6));
    });
  });

  group('instruments', () {
    List<double> retriggered(int behaviour) {
      final p = player(
        [
          event(
            'event:/i',
            placements: [
              placed(
                {
                  ...multi([single('c', frames: 48000)]),
                  'maxPolyphony': 1,
                  'polyphonyLimitBehavior': behaviour,
                },
                start: 0,
                length: 4800,
                timelocked: false,
              ),
            ],
            transitions: [
              transition(kind: 'loop', start: 9600, end: 9600, destination: 0),
            ],
          ),
        ],
        {'c': constant(0.25, 48000)},
      );
      return renderLeft(p.start('event:/i')!, 20480);
    }

    test('a re-trigger past the limit stops the oldest (2)', () {
      final l = retriggered(2);
      // The loop re-enters the placement at 9600: the old sound fades out
      // over 64 frames as the new one starts.
      expect(l[9599], closeTo(0.25, 1e-6));
      expect(l[9600 + 32], closeTo(0.25 + 0.25 * 32 / 64, 1e-6));
      expect(l[9600 + 64], closeTo(0.25, 1e-6));
    });

    test('or fails (0)', () {
      final l = retriggered(0);
      expect(l[9700], closeTo(0.25, 1e-6));
    });

    test('limits count per instance, not across instances', () {
      final p = player(
        [
          event(
            'event:/two',
            placements: [
              placed(
                {
                  ...single('c', frames: 48000),
                  'maxPolyphony': 1,
                  'polyphonyLimitBehavior': 0,
                },
                start: 0,
                length: 48000,
                timelocked: false,
              ),
            ],
          ),
        ],
        {'c': constant(0.25, 48000)},
      );
      p
        ..start('event:/two')
        ..start('event:/two');
      final o = p.render(1024)['bus:/Test']!;
      expect(o[100], closeTo(0.5, 1e-6));
    });
  });

  test('the cone angle drives type 2 parameters', () {
    final p = player(
      [
        event(
          'event:/cone',
          placements: [
            placed(single('c', frames: 48000), start: 0, length: 48000),
          ],
          parameters: [parameter('cone', maximum: 180)..['type'] = 2],
        ),
      ],
      {'c': constant(0.25, 48000)},
    );
    final i = p.start('event:/cone')!..setSpatial(30, 5, 135);
    expect(i.parameter('cone'), 135);
    i.setSpatial(30, 5, 400);
    expect(i.parameter('cone'), 180);
  });
}
