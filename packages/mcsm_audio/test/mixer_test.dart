import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio/mixer.dart';
import 'package:test/test.dart';

Map<String, Object?> busJson(
  String guid, {
  String kind = 'GBUS',
  String? output,
  double volume = 0,
  int layout = 3,
  List<Map<String, Object?>> effects = const [],
}) => {
  'guid': guid,
  'kind': kind,
  'output': output,
  'outputPath': null,
  'volume': volume,
  'pitch': 0.0,
  'inputChannelLayout': layout,
  'effects': effects,
  'sends': <Object?>[],
  'properties': <Object?>[],
};

Map<String, Object?> builtin(
  String guid,
  int type,
  List<num> params, {
  bool prefader = false,
  String? data,
}) => {
  'guid': guid,
  'kind': 'builtin',
  'dspType': type,
  'bypass': false,
  'prefader': prefader,
  'parameters': [
    for (final p in params) {'type': 0, 'value': p},
    if (data != null) {'type': 3, 'data': data},
  ],
  'properties': <Object?>[],
};

Map<String, Object?> send(String guid, String returnBus, double level) => {
  'guid': guid,
  'kind': 'send',
  'returnBus': returnBus,
  'returnPath': null,
  'level': level,
  'bypass': false,
  'prefader': false,
  'properties': <Object?>[],
};

/// A stereo buffer of [frames] holding [l]/[r].
Float32List dc(int frames, double l, [double? r]) {
  final b = Float32List(frames * 2);
  for (var i = 0; i < frames; i++) {
    b[i * 2] = l;
    b[i * 2 + 1] = r ?? l;
  }
  return b;
}

Map<String, Object?> snapshotEvent(
  String path,
  int priority,
  List<(String, int, double)> entries,
) => {
  'guid': 's-$path',
  'path': path,
  'kind': 'snapshot',
  'snapshot': {
    'guid': 'sb-$path',
    'priority': priority,
    'entries': [
      for (final (i, (t, p, v)) in entries.indexed)
        {'id': i, 'target': t, 'propertyIndex': p, 'value': v},
    ],
    'blending': false,
    'resolutionMethod': 3,
    'intensity': 100.0,
    'properties': [
      {
        'index': 3,
        'name': null,
        'method': 2,
        'type': 0,
        'mapping': null,
        'automation': [
          {
            'input': {'kind': 'parameter', 'guid': 'pi', 'name': 'Intensity'},
            'curve': [
              {'x': 0.0, 'y': 0.0, 'shape': 0.0, 'type': 0},
              {'x': 100.0, 'y': 1.0, 'shape': 0.0, 'type': 0},
            ],
          },
        ],
        'modulators': <Object?>[],
      },
    ],
  },
  'masterTrack': busJson('sm-$path', kind: 'MBUS'),
  'tracks': <Object?>[],
  'returns': <Object?>[],
  'properties': <Object?>[],
  'parameters': [
    {
      'guid': 'pi',
      'name': 'Intensity',
      'type': 0,
      'minimum': 0.0,
      'maximum': 100.0,
      'defaultValue': 100.0,
      'instruments': <Object?>[],
    },
  ],
};

double db(double g) => 20 * math.log(g) / math.ln10;

void main() {
  /// master ← music (−1 dB, compressor keyed from the voice bus) and
  /// voice (sidechain tap), sfx (send to the reverb return).
  MixerGraph graph({
    String compressorData = '01000000',
    double threshold = -30,
  }) => MixerGraph.fromJson(
    {
      'buses': [
        busJson('master', kind: 'MBUS', volume: -6),
        busJson(
          'music',
          output: 'master',
          volume: -1,
          effects: [
            builtin('comp', 18, [
              threshold,
              2.5,
              20,
              200,
              0,
            ], data: compressorData),
          ],
        ),
        busJson(
          'voice',
          output: 'master',
          effects: [
            {
              'guid': 'sc',
              'kind': 'sidechain',
              'active': true,
              'targets': ['comp'],
              'prefader': false,
            },
          ],
        ),
        busJson('sfx', output: 'master', effects: [send('snd', 'verb', -6)]),
        busJson('verb', kind: 'RBUS', output: 'master'),
        busJson('mono', output: 'master', layout: 2),
      ],
      'vcas': <Object?>[],
      'sidechains': [
        {
          'guid': 'sc',
          'active': true,
          'targets': ['comp'],
        },
      ],
    },
    paths: {
      'master': 'bus:/',
      'music': 'bus:/Music',
      'voice': 'bus:/Voice',
      'sfx': 'bus:/SFX',
      'verb': 'bus:/Reverb',
      'mono': 'bus:/Mono',
    },
  );

  test('an input reaches the master through its buses\' volumes', () {
    final g = graph();
    final out = g.render({'bus:/Music': dc(1024, 0.5)}, 1024);
    expect(out[1000], closeTo(0.5 * math.pow(10, -7 / 20), 1e-6));
  });

  test('a send at level L puts L × the signal on the return', () {
    final g = graph();
    g.render({'bus:/SFX': dc(1024, 0.5)}, 1024);
    final sfx = g.bus('bus:/SFX')!, verb = g.bus('bus:/Reverb')!;
    expect(
      verb.output[2000],
      closeTo(sfx.output[2000] * math.pow(10, -6 / 20), 1e-6),
    );
  });

  test('a stereo input into a mono bus downmixes (L + R)·0.7071, and the mono '
      'bus upmixes into its stereo parent at 0.7071 per side', () {
    final g = graph();
    final out = g.render({'bus:/Mono': dc(1024, 0.5, 0.3)}, 1024);
    final want =
        (0.5 + 0.3) * math.sqrt1_2 * math.sqrt1_2 * math.pow(10, -6 / 20);
    expect(out[1000], closeTo(want, 1e-6));
    expect(out[1001], closeTo(want, 1e-6));
  });

  test('the sidechain compressor ducks the music while the voice feeds it; '
      'without the sidechain flag it keys itself', () {
    double musicGain(String data) {
      final g = graph(compressorData: data);
      var last = 0.0;
      for (var b = 0; b < 48; b++) {
        final out = g.render({
          'bus:/Music': dc(1024, 0.01),
          'bus:/Voice': dc(1024, 0.5),
        }, 1024);
        last = g.bus('bus:/Music')!.output[1000] / 0.01;
        expect(out.every((v) => v.isFinite), isTrue);
      }
      return db(last) + 1; // past the bus's own −1 dB
    }

    expect(musicGain('01000000'), lessThan(-10));
    expect(musicGain('00000000'), closeTo(0, 0.1));
  });

  test('a silent strip skips its chain, yet its compressor releases as '
      'silence would', () {
    final g = graph(threshold: -40);
    // The music compresses itself (the sidechain flag off), then goes silent
    // for 2 s (skipped), then returns: fully released, as FMOD's would be.
    final gg = graph(compressorData: '00000000', threshold: -40);
    for (var b = 0; b < 20; b++) {
      gg.render({'bus:/Music': dc(1024, 0.5)}, 1024);
    }
    expect(db(gg.bus('bus:/Music')!.output[1000] / 0.5) + 1, lessThan(-10));
    for (var b = 0; b < 94; b++) {
      gg.render({}, 1024);
    }
    gg.render({'bus:/Music': dc(1024, 0.001)}, 1024);
    expect(db(gg.bus('bus:/Music')!.output[10] / 0.001) + 1, closeTo(0, 0.1));
    expect(g.problems, isEmpty);
  });

  group('snapshots', () {
    MixerGraph withSnapshots() => graph()
      ..addSnapshots([
        EventDef.fromJson(
          snapshotEvent('snapshot:/Low', 7, [('music', 0, -80)]),
        ),
        EventDef.fromJson(
          snapshotEvent('snapshot:/High', 17, [('music', 0, 0)]),
        ),
        EventDef.fromJson(snapshotEvent('snapshot:/Verb', 7, [('snd', 0, 0)])),
      ]);

    double music(MixerGraph g) {
      g.render({'bus:/Music': dc(1024, 0.5)}, 1024);
      final out = g.render({'bus:/Music': dc(1024, 0.5)}, 1024);
      return db(out[1000] / 0.5) + 7;
    }

    test('at intensity 1 a snapshot sets its targets', () {
      final g = withSnapshots();
      g.startSnapshot('snapshot:/Verb');
      g.render({'bus:/SFX': dc(1024, 0.5)}, 1024);
      g.render({'bus:/SFX': dc(1024, 0.5)}, 1024);
      final sfx = g.bus('bus:/SFX')!, verb = g.bus('bus:/Reverb')!;
      expect(verb.output[2000], closeTo(sfx.output[2000], 1e-6));
    });

    test('at intensity 0.5 a volume entry interpolates in linear gain '
        '(O: −6.02 dB toward −80)', () {
      final g = withSnapshots();
      g.startSnapshot('snapshot:/Low')!.setParameter('Intensity', 50);
      expect(music(g), closeTo(-6.02, 0.02));
    });

    test('a fader change while the strip is skipped (silent) holds on resume: '
        'no ramp from the stale gain', () {
      final g = withSnapshots();
      for (var b = 0; b < 2; b++) {
        g.render({'bus:/Music': dc(1024, 0.5)}, 1024);
      }
      for (var b = 0; b < 4; b++) {
        g.render({}, 1024);
      }
      g.startSnapshot('snapshot:/Low');
      for (var b = 0; b < 2; b++) {
        g.render({}, 1024);
      }
      g.render({'bus:/Music': dc(1024, 0.5)}, 1024);
      final out = g.bus('bus:/Music')!.output;
      for (final i in [0, 200, 800]) {
        expect(db(out[i * 2].abs() / 0.5 + 1e-12), lessThan(-60), reason: '$i');
      }
    });

    test(
      'an EQ gain entry at intensity 0.5 interpolates in linear gain (O: '
      'SFX Mix EQ High at 50 → the high band −6.0 dB, at 56.7 → −7.24 dB)',
      () {
        final g =
            MixerGraph.fromJson(
              {
                'buses': [
                  busJson('master', kind: 'MBUS'),
                  busJson(
                    'sfx',
                    output: 'master',
                    effects: [
                      builtin('eq', 28, [0, 0, 0, 400, 4000, 1]),
                    ],
                  ),
                ],
                'vcas': <Object?>[],
                'sidechains': <Object?>[],
              },
              paths: {'master': 'bus:/', 'sfx': 'bus:/SFX'},
            )..addSnapshots([
              EventDef.fromJson(
                snapshotEvent('snapshot:/Eq', 7, [('eq', 1002, -80)]),
              ),
            ]);
        double level(int blocks) {
          var e = 0.0, n = 0;
          for (var b = 0; b < blocks; b++) {
            final x = Float32List(2048);
            for (var i = 0; i < 1024; i++) {
              x[i * 2] = x[i * 2 + 1] =
                  0.5 * math.sin(2 * math.pi * 12000 * (b * 1024 + i) / 48000);
            }
            final out = g.render({'bus:/SFX': x}, 1024);
            if (b < blocks ~/ 2) continue;
            for (var i = 0; i < 2048; i += 2) {
              e += out[i] * out[i];
              n++;
            }
          }
          return 10 * math.log(e / n) / math.ln10;
        }

        final open = level(16);
        final eq = g.startSnapshot('snapshot:/Eq')!
          ..setParameter('Intensity', 50);
        expect(level(16) - open, closeTo(-6.02, 0.3));
        // Stopped, the band goes back to its stored gain (O: FMOD 1.09,
        // Underwater_com's three-EQ on bus:/Voice/Langs).
        eq.stop();
        expect(level(16) - open, closeTo(0, 0.01));
      },
    );

    test('a higher-priority snapshot applies over a lower one; stopping it '
        'returns the lower one\'s value', () {
      final g = withSnapshots();
      g.startSnapshot('snapshot:/Low');
      final high = g.startSnapshot('snapshot:/High')!;
      // 0 dB over the bus's stored −1 dB.
      expect(music(g), closeTo(1, 0.02));
      high.stop();
      expect(music(g), lessThan(-60));
    });

    test('two snapshots at different priorities and intensities blend in '
        'priority order; stopping one ramps over a block (no click)', () {
      final g = withSnapshots();
      g.startSnapshot('snapshot:/Low')!.setParameter('Intensity', 50);
      final high = g.startSnapshot('snapshot:/High')!
        ..setParameter('Intensity', 50);
      // From the bus's −1 dB: Low halves it (linear gain), High pulls that
      // halfway to 0 dB.
      final base = math.pow(10, -1 / 20);
      final low = base * 0.5, both = low + (1 - low) * 0.5;
      expect(music(g), closeTo(20 * math.log(both) / math.ln10 + 1, 0.02));
      high.stop();
      final out = g.render({'bus:/Music': dc(1024, 0.5)}, 1024);
      var maxStep = 0.0;
      for (var i = 1; i < 1024; i++) {
        maxStep = math.max(maxStep, (out[i * 2] - out[(i - 1) * 2]).abs());
      }
      expect(maxStep, lessThan(1e-3));
      expect(out[0], greaterThan(out[2046]));
    });

    test('an unknown snapshot is a problem, not an error', () {
      final g = withSnapshots();
      expect(g.startSnapshot('snapshot:/Nope'), isNull);
      expect(g.problems, contains(contains('snapshot:/Nope')));
    });
  });
}
