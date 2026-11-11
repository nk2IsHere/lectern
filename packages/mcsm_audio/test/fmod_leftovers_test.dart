import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio/mixer.dart';
import 'package:test/test.dart';

import 'support/event_json.dart';

/// FMOD 1.06's chorus, start offsets (property 9), a scatterer's pitch
/// AHDSR and snapshot instruments (docs/formats/fmod-bank.md).
void main() {
  group('chorus (DSP 14)', () {
    Float32List impulses(int frames, {int every = 2400}) {
      final b = Float32List(frames * 2);
      for (var i = 100; i < frames; i += every) {
        b[i * 2] = b[i * 2 + 1] = 0.5;
      }
      return b;
    }

    test('at rate 0 the left tap has no delay and the right one is a '
        'quarter period on: depth 50 → 600 samples (O)', () {
      final c = Chorus()
        ..set(0, 100)
        ..set(1, 0)
        ..set(2, 50);
      final b = impulses(4800);
      for (var at = 0; at < 4800; at += 1024) {
        final n = math.min(1024, 4800 - at);
        final blk = Float32List.sublistView(b, at * 2, (at + n) * 2);
        c.process(blk, n);
      }
      // Dry 2/3 plus the left tap (2/3) on the impulse itself.
      expect(b[100 * 2], closeTo(0.5 * 4 / 3, 1e-4));
      // Right: the dry impulse, then the tap split over 600/601 (the delay
      // is 600·(1 − cos(π/2 − ε)), just over 600).
      expect(b[100 * 2 + 1], closeTo(0.5 * 2 / 3, 1e-4));
      expect(b[700 * 2 + 1] + b[701 * 2 + 1], closeTo(0.5 * 2 / 3, 1e-3));
      expect(b[700 * 2 + 1], greaterThan(b[701 * 2 + 1]));
    });

    test('below mix 50 the right channel is dry only', () {
      final c = Chorus()..set(0, 30);
      final b = impulses(4800);
      c.process(b, 4800);
      expect(b[100 * 2 + 1], closeTo(0.5 * 200 / 230, 1e-6));
      var wet = 0.0;
      for (var i = 101; i < 2500; i++) {
        wet += b[i * 2 + 1].abs();
      }
      expect(wet, 0);
    });

    test('a mono signal takes the left tap and stays mono', () {
      final c = Chorus()..set(0, 100);
      final b = impulses(2400);
      expect(c.process(b, 2400, mono: true), isTrue);
      for (var i = 0; i < 2400; i++) {
        expect(b[i * 2 + 1], b[i * 2]);
      }
    });
  });

  group('start offset (property 9)', () {
    test('a single starts its initial seek position (ms) in', () {
      final p = player(
        [
          event(
            'event:/seek',
            placements: [
              placed(
                single('r', frames: 48000)..['initialSeekPosition'] = 250.0,
                start: 0,
                length: 4800,
                timelocked: false,
              ),
            ],
          ),
        ],
        {'r': counting(48000)},
      );
      final l = renderLeft(p.start('event:/seek')!, 2048);
      expect(l[0], closeTo(12000 / 48000, 1e-6));
      expect(l[1000], closeTo(13000 / 48000, 1e-6));
      expect(p.problems, isEmpty);
    });

    test('a modulator moves it by percent of the 0–10000 ms span, past the '
        'end it wraps, below 0 it clamps', () {
      List<double> run(double pct) {
        final p = player(
          [
            event(
              'event:/mod',
              placements: [
                placed(
                  {
                    ...multi([single('r', frames: 48000)]),
                    'properties': [
                      prop(
                        9,
                        mapping: [
                          [0, 0],
                          [1, 10000],
                        ],
                        modulators: [
                          {'type': 'random', 'minimum': pct, 'maximum': pct},
                        ],
                      ),
                    ],
                  },
                  start: 0,
                  length: 4800,
                  timelocked: false,
                ),
              ],
            ),
          ],
          {'r': counting(48000)},
        );
        return renderLeft(p.start('event:/mod')!, 1024);
      }

      // 5 % → 500 ms; 30 % → 3000 ms = 144,000 samples, mod 48,000 = 0.
      expect(run(5)[0], closeTo(24000 / 48000, 1e-6));
      expect(run(30)[10], closeTo(10 / 48000, 1e-6));
      expect(run(-10)[10], closeTo(10 / 48000, 1e-6));
    });
  });

  group('a scatterer\'s pitch AHDSR', () {
    Map<String, Object?> wool(Map<String, Object?> env, {int length = 96000}) =>
        event(
          'event:/wool',
          placements: [
            placed(
              {
                ...multi([single('r', frames: 480000)]),
                'guid': 'sc-wool',
                'kind': 'scatterer',
                'playMode': 0,
                'spawnIntervalMin': 7.2,
                'spawnIntervalMax': 7.2,
                'spawnCount': 0,
                'maxSpawnPolyphony': 16,
                'properties': [
                  prop(
                    1,
                    mapping: [
                      [-1, -24],
                      [1, 24],
                    ],
                    modulators: [
                      {'type': 'ahdsr', ...env},
                    ],
                  ),
                ],
              },
              start: 0,
              length: length,
              timelocked: false,
            ),
          ],
        );

    /// The spawn's playback rate (source frames per frame) over block [k].
    List<double> rates(Map<String, Object?> env, int blocks, {int? length}) {
      final p = player(
        [wool(env, length: length ?? 96000)],
        {'r': counting(480000)},
      );
      final l = renderLeft(p.start('event:/wool')!, blocks * 1024);
      return [
        for (var k = 0; k + 1 < blocks; k++)
          (l[(k + 1) * 1024] - l[k * 1024]) * 480000 / 1024,
      ];
    }

    test('levels are percent of the 48-semitone span, within ±24 (O)', () {
      Map<String, Object?> flat(double v) => {
        'initial': v, 'peak': v, 'sustain': v, //
        'attack': 0.1, 'hold': 1.0, 'decay': 1.0, 'release': 1.0,
      };
      expect(rates(flat(-25), 3)[1], closeTo(math.pow(2, -1), 1e-6));
      expect(rates(flat(50), 3)[1], closeTo(4, 1e-6));
      expect(rates(flat(60), 3)[1], closeTo(4, 1e-6));
    });

    test('linear attack; leaving its region releases it toward 0', () {
      final r = rates(
        {
          'initial': -50.0, 'peak': 50.0, 'sustain': 50.0, //
          'attack': 1.0, 'hold': 10.0, 'decay': 1.0, 'release': 2.0,
        },
        140,
        length: 72000,
      );
      double st(double x) => 12 * math.log(x) / math.ln2;
      // Block k plays at the level of k·1024 frames in.
      expect(st(r[0]), closeTo(-24, 1e-4));
      expect(st(r[23]), closeTo(-24 + 48 * 23 * 1024 / 48000, 1e-4));
      // Released at 1.5 s from 50 % (+24): 2 s to 0.
      final k = 100; // 2.133 s: 0.6 s into the release
      final into = k * 1024 / 48000 - 72000 / 48000;
      expect(st(r[k]), closeTo(24 * (1 - (into + 0.0213) / 2), 0.4));
    });
  });

  group('snapshot instruments', () {
    test('play the snapshot at the instrument\'s intensity while it plays', () {
      final duck = {
        ...event('snapshot:/duck', parameters: [parameter('amount')]),
        'guid': 'snap-duck',
        'kind': 'snapshot',
        'inputBus': null,
        'snapshot': {
          'priority': 1,
          'entries': [
            {'id': 1, 'target': 'b', 'propertyIndex': 0, 'value': -20.0},
          ],
          'intensity': 100.0,
          'properties': [
            prop(
              3,
              mapping: [
                [0, 0],
                [1, 100],
              ],
              automation: [
                byParameter('amount', [curvePoint(0, 0), curvePoint(1, 1)]),
              ],
            ),
          ],
        },
      };
      final p = player([
        event(
          'event:/inVR',
          placements: [
            placed(
              {
                'guid': 'evi',
                'kind': 'event',
                'volume': 0.0,
                'pitch': 0.0,
                'loopCount': -1,
                'flags': 1,
                'output': {'bus': master},
                'snapshotIntensity': 80.0,
                'parameterStubs': [
                  {
                    'stubIndex': 7,
                    'parameter': 'p-amount',
                    'initialValue': 0.5,
                  },
                ],
                'properties': <Object?>[],
                'event': duck,
              },
              start: 0,
              length: 9600,
              timelocked: false,
            ),
          ],
        ),
      ], {});
      final started = <SnapshotInstance>[];
      var order = 0;
      p.startSnapshot = (d) {
        final s = SnapshotInstance(d, order++);
        started.add(s);
        return s;
      };
      final i = p.start('event:/inVR')!;
      renderLeft(i, 2048);
      expect(started, hasLength(1));
      expect(started.single.intensity, closeTo(0.4, 1e-9));
      i.stop(fade: false);
      renderLeft(i, 2048);
      expect(started.single.stopped, isTrue);
      expect(p.problems, isEmpty);
    });

    // S2's mix events drive their nested snapshots' entries through the
    // snapshot's parameters: "MUS ME Reverb" stores its send at 0 dB and
    // maps "MUS Reverb" −80 to −80 dB (FMOD 1.09).
    test('an entry follows its automation at the snapshot\'s parameters', () {
      final d = EventDef.fromJson({
        'guid': 'snap',
        'path': 'snapshot:/MUS Mix/MUS ME Reverb',
        'kind': 'snapshot',
        'masterTrack': {'guid': 'm', 'kind': 'MBUS', 'effects': []},
        'parameters': [
          {
            'guid': 'p-rev',
            'name': 'MUS Reverb',
            'type': 0,
            'minimum': -80.0,
            'maximum': 10.0,
            'defaultValue': -80.0,
          },
        ],
        'snapshot': {
          'priority': 5,
          'intensity': 100.0,
          'entries': [
            {'id': 7, 'target': 'send', 'propertyIndex': 0, 'value': 0.0},
          ],
          'properties': [
            {
              'index': 7,
              'method': 2,
              'type': 1,
              'mapping': [
                [-42.0, -80.0],
                [0.0, 0.0],
                [10.0, 10.0],
              ],
              'automation': [
                {
                  'input': {'kind': 'parameter', 'guid': 'p-rev'},
                  'curve': [
                    {'x': -80.0, 'y': -42.0, 'shape': 0.0, 'type': 0},
                    {'x': 0.0, 'y': 0.0, 'shape': 0.0, 'type': 0},
                    {'x': 10.0, 'y': 10.0, 'shape': 0.0, 'type': 0},
                  ],
                },
              ],
              'modulators': <Object?>[],
            },
          ],
        },
      });
      final s = SnapshotInstance(d, 0);
      expect(s.entryValue(0), closeTo(-80, 1e-9));
      s.setParameterGuid('p-rev', 0);
      expect(s.entryValue(0), closeTo(0, 1e-9));
    });
  });
}

/// A stereo ramp: frame i holds i / [frames].
PcmSource counting(int frames) => MemoryPcmSource(
  Float32List.fromList([
    for (var i = 0; i < frames; i++) ...[i / frames, i / frames],
  ]),
  channels: 2,
  sampleRate: 48000,
);
