import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:test/test.dart';

import 'support/event_json.dart';

void main() {
  group('timeline', () {
    test('a timelocked single plays from its box start and is cut at the box '
        'end', () {
      final p = player(
        [
          event(
            'event:/box',
            placements: [placed(single('a'), start: 24000, length: 28800)],
          ),
        ],
        {'a': constant(0.5, 48000)},
      );
      final l = renderLeft(p.start('event:/box')!, 96000);
      expect(l.sublist(0, 24000).every((v) => v == 0), isTrue);
      expect(l.sublist(24000, 52800).every((v) => v == 0.5), isTrue);
      expect(l.sublist(52800).every((v) => v == 0), isTrue);
    });

    test('a timelocked single shorter than its box repeats to fill it '
        '(O: SFX_Waterfall, SFX_metal_move_1)', () {
      final p = player(
        [
          event(
            'event:/fill',
            placements: [placed(single('r'), start: 0, length: 70000)],
          ),
        ],
        {'r': ramp(30000)},
      );
      final l = renderLeft(p.start('event:/fill')!, 80000);
      expect(l[29999], closeTo(29999 / 30000, 1e-6));
      expect(l[30000], 0);
      expect(l[30010], closeTo(10 / 30000, 1e-6));
      expect(l[60005], closeTo(5 / 30000, 1e-6));
      expect(l[69999], closeTo(9999 / 30000, 1e-6));
      expect(l.sublist(70000).every((v) => v == 0), isTrue);
    });

    test('a seek starts timelocked content offset into its sample', () {
      final p = player(
        [
          event(
            'event:/seek',
            placements: [placed(single('r'), start: 0, length: 48000)],
          ),
        ],
        {'r': ramp(48000)},
      );
      final l = renderLeft(p.start('event:/seek', seek: 0.25)!, 1024);
      expect(l.first, closeTo(0.25, 1e-6));
    });

    test('a loop region jumps back to its start', () {
      final p = player(
        [
          event(
            'event:/loop',
            placements: [placed(single('r'), start: 0, length: 48000)],
            transitions: [
              transition(
                kind: 'loop',
                start: 24000,
                end: 24000,
                destination: 0,
              ),
            ],
          ),
        ],
        {'r': ramp(48000)},
      );
      final l = renderLeft(p.start('event:/loop')!, 60000);
      for (final i in [0, 23999, 24000, 30000, 48000, 59999]) {
        expect(l[i], closeTo((i % 24000) / 48000, 1e-6), reason: '$i');
      }
    });

    test('a transition marker jumps when its condition holds', () {
      Map<String, Object?> skip() => event(
        'event:/skip',
        placements: [placed(single('r'), start: 0, length: 48000)],
        parameters: [parameter('Skip Intro')],
        transitions: [
          transition(
            kind: 'transition',
            start: 0,
            end: 0,
            destination: 24000,
            parameter: 'Skip Intro',
            minimum: 0.765,
          ),
        ],
      );
      final p = player([skip()], {'r': ramp(48000)});
      final skipped = p.start('event:/skip')!..setParameter('Skip Intro', 1);
      expect(renderLeft(skipped, 1024).first, closeTo(0.5, 1e-6));
      expect(renderLeft(p.start('event:/skip')!, 1024).first, 0);
    });

    group(
      'a quantized transition (unit 2 × 4 = two beats; 0.48 s lookahead)',
      () {
        Map<String, Object?> music() => event(
          'event:/music',
          tempo: 120, // a beat is 24000 samples
          placements: [
            placed(single('a', frames: 480000), start: 0, length: 480000),
            placed(single('b'), start: 480000, length: 48000),
          ],
          parameters: [parameter('Go')],
          transitions: [
            transition(
              kind: 'transition',
              start: 0,
              end: 480000,
              destination: 480000,
              parameter: 'Go',
              minimum: 0.5,
              unit: 2,
              multiplier: 4,
            ),
          ],
        );

        double after(int setAt, int at) {
          final p = player(
            [music()],
            {'a': constant(0.25, 480000), 'b': constant(0.75, 48000)},
          );
          final i = p.start('event:/music')!;
          final l = renderLeft(i, setAt);
          i.setParameter('Go', 1);
          l.addAll(renderLeft(i, at + 1 - setAt));
          return l[at];
        }

        test('set 0.3 s in: the jump lands on the 1 s grid point', () {
          expect(after(14336, 47999), 0.25);
          expect(after(14336, 48000), 0.75);
        });

        test('set 0.6 s in: 1 s is inside the lookahead, so 2 s', () {
          expect(after(28672, 95999), 0.25);
          expect(after(28672, 96000), 0.75);
        });
      },
    );
  });

  group('properties', () {
    test('a shaped curve bends exponentially: (e^(7st) − 1)/(e^(7s) − 1)', () {
      final c = Curve.fromJson([curvePoint(0, 0, 1), curvePoint(1, -42)]);
      final f = (math.exp(3.5) - 1) / (math.exp(7) - 1);
      expect(c.at(0.5), closeTo(-42 * f, 1e-9));
      expect(c.at(-1), 0);
      expect(c.at(2), -42);
      final linear = Curve.fromJson([curvePoint(0, 0), curvePoint(1, -42)]);
      expect(linear.at(0.25), closeTo(-10.5, 1e-12));
    });

    test('automation drives a track volume in UI units through the fader '
        'map', () {
      final p = player(
        [
          event(
            'event:/level',
            tracks: [
              track(
                't1',
                properties: [
                  prop(
                    0,
                    mapping: volumeMap,
                    automation: [
                      byParameter('Level', [
                        curvePoint(0, -42),
                        curvePoint(1, 0),
                      ]),
                    ],
                  ),
                ],
              ),
            ],
            placements: [
              placed(single('a', bus: 't1'), start: 0, length: 48000),
            ],
            parameters: [parameter('Level')],
          ),
        ],
        {'a': constant(1, 48000)},
      );
      final i = p.start('event:/level')!..setParameter('Level', 0.5);
      // UI −21 → −30 + 6/7·10 dB.
      final want = math.pow(10, (-30 + 60 / 7) / 20);
      expect(renderLeft(i, 4096)[3000], closeTo(want, 1e-5));
    });

    test('a timeline fade-gain curve scales its instrument', () {
      final fade = {
        'input': {'kind': 'timeline', 'guid': 'tl'},
        'curve': [curvePoint(0, 0), curvePoint(24000, 1)],
      };
      final p = player(
        [
          event(
            'event:/fade',
            placements: [
              placed(
                single(
                  'a',
                  properties: [
                    prop(4, automation: [fade]),
                  ],
                ),
                start: 0,
                length: 48000,
              ),
            ],
          ),
        ],
        {'a': constant(1, 48000)},
      );
      final l = renderLeft(p.start('event:/fade')!, 30000);
      expect(l[12000], closeTo(0.5, 1e-4));
      expect(l[29000], closeTo(1, 1e-6));
    });

    test('random pitch spans ±value % of 48 semitones, drawn per instance and '
        'repeatable by seed', () {
      Map<String, Object?> e() => event(
        'event:/pitch',
        placements: [
          placed(
            single(
              'r',
              frames: 480000,
              properties: [
                prop(
                  1,
                  modulators: [
                    {'type': 'random', 'minimum': -4.1667, 'maximum': 4.1667},
                  ],
                ),
              ],
            ),
            start: 0,
            length: 480000,
            timelocked: false,
          ),
        ],
      );
      List<double> draws(int seed) {
        final p = player([e()], {'r': ramp(480000)}, seed: seed);
        return [
          for (var k = 0; k < 24; k++)
            () {
              // After 24000 output frames a ramp of 480000 reads 0.05 · ratio.
              final v = renderLeft(p.start('event:/pitch')!, 24001)[24000];
              return 12 * math.log(v / 0.05) / math.ln2;
            }(),
        ];
      }

      final a = draws(7);
      expect(a.every((st) => st.abs() <= 2.0001), isTrue, reason: '$a');
      expect(a.map((st) => st.abs()).reduce(math.max), greaterThan(1.2));
      expect(draws(7), a);
      expect(draws(8), isNot(a));
    });
  });

  group('instruments', () {
    test('an async multi plays its whole take past its box, once per entry, '
        'never repeating the previous take', () {
      final p = player(
        [
          event(
            'event:/multi',
            placements: [
              placed(
                multi([single('x', frames: 12000), single('y', frames: 12000)]),
                start: 0,
                length: 4800,
                timelocked: false,
              ),
            ],
            transitions: [
              transition(
                kind: 'loop',
                start: 24000,
                end: 24000,
                destination: 0,
              ),
            ],
          ),
        ],
        {'x': constant(1, 12000), 'y': constant(2, 12000)},
      );
      final l = renderLeft(p.start('event:/multi')!, 96000);
      final takes = [
        for (final at in [1000, 25000, 49000, 73000]) l[at],
      ];
      expect(takes.toSet(), {1.0, 2.0});
      for (var k = 1; k < takes.length; k++) {
        expect(takes[k], isNot(takes[k - 1]));
      }
      // The take outlives its 4800-sample box, and ends with its sample.
      expect(l[11999], isNonZero);
      expect(l[12000], 0);
    });

    test('a one-shot async multi ends the event when its take ends', () {
      final p = player(
        [
          event(
            'event:/once',
            placements: [
              placed(
                multi([single('x', frames: 12000)]),
                start: 0,
                length: 4800,
                timelocked: false,
              ),
            ],
          ),
        ],
        {'x': constant(1, 12000)},
      );
      final i = p.start('event:/once')!;
      renderLeft(i, 11264);
      expect(i.isDone, isFalse);
      renderLeft(i, 2048);
      expect(i.isDone, isTrue);
    });

    test('a programmer instrument on a parameter sheet plays the given source '
        'from the start; the event ends with it', () {
      final p = player([
        event(
          'event:/Langs/Character 2D',
          parameters: [
            parameter(
              'LangRes Trigger',
              instruments: [
                {'start': 0.0, 'length': 1.00001, 'instrument': programmer()},
              ],
            ),
          ],
        ),
      ], const {});
      final i = p.start(
        'event:/Langs/Character 2D',
        programmer: constant(0.3, 4800, mono: true),
      )!;
      final l = renderLeft(i, 6144);
      // A mono voice into Character 2D's stereo master upmixes at 0.7071.
      expect(l[0], closeTo(0.3 * math.sqrt1_2, 1e-6));
      expect(l[4799], closeTo(0.3 * math.sqrt1_2, 1e-6));
      expect(l[4800], 0);
      expect(i.isDone, isTrue);
    });

    test('a programmer instrument with no sound given is silent, not a '
        'problem (non-dialog channels get none: REPORT-bridge §3)', () {
      final p = player([
        event(
          'event:/nv',
          parameters: [
            parameter(
              'LangRes Trigger',
              instruments: [
                {'start': 0.0, 'length': 1.00001, 'instrument': programmer()},
              ],
            ),
          ],
        ),
      ], const {});
      final l = renderLeft(p.start('event:/nv')!, 2048);
      expect(l.every((v) => v == 0), isTrue);
      expect(p.problems, isEmpty);
    });

    test('a 44.1 kHz source plays at its own rate', () {
      final src = MemoryPcmSource(
        Float32List.fromList([for (var i = 0; i < 44100; i++) i / 44100]),
        channels: 1,
        sampleRate: 44100,
      );
      final p = player([
        event(
          'event:/Langs/Character 2D',
          parameters: [
            parameter(
              'LangRes Trigger',
              instruments: [
                {'start': 0.0, 'length': 1.00001, 'instrument': programmer()},
              ],
            ),
          ],
        ),
      ], const {});
      final l = renderLeft(
        p.start('event:/Langs/Character 2D', programmer: src)!,
        24001,
      );
      expect(l[24000], closeTo(0.5 * math.sqrt1_2, 1e-4));
    });
  });

  group('lifecycle', () {
    test('stop ends the instance after a 64-frame declick', () {
      final p = player(
        [
          event(
            'event:/stop',
            placements: [placed(single('a'), start: 0, length: 96000)],
          ),
        ],
        {'a': constant(1, 96000)},
      );
      final i = p.start('event:/stop')!;
      renderLeft(i, 2048);
      i.stop();
      final l = renderLeft(i, 1024);
      expect(l[0], closeTo(1, 1e-6));
      expect(l[32], allOf(greaterThan(0), lessThan(1)));
      expect(l.sublist(64).every((v) => v == 0), isTrue);
      expect(i.isDone, isTrue);
    });

    test('an unknown event or a missing sample is a problem reported once, '
        'never an error', () {
      final p = player([
        event(
          'event:/gap',
          placements: [placed(single('missing'), start: 0, length: 4800)],
        ),
      ], const {});
      expect(p.start('event:/nope'), isNull);
      expect(p.start('event:/nope'), isNull);
      final l = renderLeft(p.start('event:/gap')!, 4096);
      renderLeft(p.start('event:/gap')!, 4096);
      expect(l.every((v) => v == 0), isTrue);
      expect(p.problems, hasLength(2));
      expect(p.problems, contains(contains('event:/nope')));
      expect(p.problems, contains(contains('missing')));
    });

    test('the player mixes instances into their input buses\' outputs and '
        'drops finished ones', () {
      final p = player(
        [
          event(
            'event:/a',
            outputPath: 'bus:/A',
            placements: [placed(single('a'), start: 0, length: 1024)],
          ),
          event(
            'event:/b',
            outputPath: 'bus:/B',
            placements: [placed(single('a'), start: 0, length: 48000)],
          ),
        ],
        {'a': constant(0.5, 48000)},
      );
      p
        ..start('event:/a')
        ..start('event:/b')
        ..start('event:/b');
      final first = p.render(1024);
      expect(first.keys.toSet(), {'bus:/A', 'bus:/B'});
      expect(first['bus:/A']![0], 0.5);
      expect(first['bus:/B']![1], 1.0);
      p.render(1024);
      expect(p.instances, hasLength(2));
    });
  });

  group('event buses (the mixer\'s strips)', () {
    Map<String, Object?> panFx() => {
      'guid': 'fx-pan',
      'kind': 'builtin',
      'dspType': 27,
      'bypass': false,
      'prefader': false,
      'parameters': [
        {'type': 1, 'value': 1},
        {'type': 0, 'value': 0.0},
      ],
      'properties': [
        {
          'index': 1001,
          'name': 'effectParam1',
          'method': 2,
          'type': 0,
          'mapping': [
            [-1.0, -100.0],
            [0.0, 0.0],
            [1.0, 100.0],
          ],
          'automation': [
            byParameter('Pan', [curvePoint(-1, -1), curvePoint(1, 1)]),
          ],
          'modulators': <Object?>[],
        },
      ],
    };

    PcmSource monoTone() => constant(0.5, 48000, mono: true);

    test('a mono master pans at constant power; Pan automation moves it', () {
      final p = player(
        [
          event(
            'event:/sfx',
            masterLayout: 2,
            masterEffects: [panFx()],
            placements: [placed(single('a'), start: 0, length: 48000)],
            parameters: [parameter('Pan', minimum: -1)],
          ),
        ],
        {'a': monoTone()},
      );
      final centre = p.start('event:/sfx')!;
      final buf = Float32List(2048);
      centre.render(buf, 1024);
      expect(buf[100], closeTo(0.5 * math.sqrt1_2, 1e-6));
      expect(buf[101], closeTo(0.5 * math.sqrt1_2, 1e-6));
      final right = p.start('event:/sfx')!..setParameter('Pan', 1);
      buf.fillRange(0, buf.length, 0);
      right.render(buf, 1024);
      expect(buf[100], closeTo(0, 1e-6));
      expect(buf[101], closeTo(0.5, 1e-6));
    });

    test('a send to a mixer return arrives in the player\'s output under its '
        'path', () {
      final p = player(
        [
          event(
            'event:/verb',
            outputPath: 'bus:/SFX',
            masterEffects: [
              {
                'guid': 'fx-send',
                'kind': 'send',
                'returnBus': 'r-global',
                'returnPath': 'bus:/Reverb',
                'level': -6.0,
                'bypass': false,
                'prefader': false,
                'properties': <Object?>[],
              },
            ],
            placements: [placed(single('a'), start: 0, length: 48000)],
          ),
        ],
        {'a': constant(0.5, 48000)},
      );
      p.start('event:/verb');
      final out = p.render(1024);
      expect(out['bus:/SFX']![100], closeTo(0.5, 1e-6));
      expect(
        out['bus:/Reverb']![100],
        closeTo(0.5 * math.pow(10, -6 / 20), 1e-6),
      );
    });
  });

  group('instance volume (O: FMOD 1.06, docs/formats/fmod-bank.md)', () {
    Map<String, Object?> send(String guid, String path, {required bool pre}) =>
        {
          'guid': guid,
          'kind': 'send',
          'returnBus': 'r-$guid',
          'returnPath': path,
          'level': 0.0,
          'bypass': false,
          'prefader': pre,
          'properties': <Object?>[],
        };

    test('is the master track\'s fader: a post-fader send follows it, a '
        'pre-fader send keeps its level', () {
      final p = player(
        [
          event(
            'event:/sends',
            outputPath: 'bus:/SFX',
            masterEffects: [
              send('pre', 'bus:/Pre', pre: true),
              send('post', 'bus:/Post', pre: false),
            ],
            placements: [placed(single('a'), start: 0, length: 48000)],
          ),
        ],
        {'a': constant(0.5, 48000)},
      );
      p.start('event:/sends')!.volume = 0.04;
      final out = p.render(1024);
      expect(out['bus:/SFX']![100], closeTo(0.02, 1e-6));
      expect(out['bus:/Post']![100], closeTo(0.02, 1e-6));
      expect(out['bus:/Pre']![100], closeTo(0.5, 1e-6));
    });
  });

  group('data still loading (REPORT-audio-loading §2)', () {
    test('a timelocked instrument holds the timeline until its data is '
        'there, then plays from its first sample', () {
      final src = _Loading(ramp(48000));
      final p = player(
        [
          event(
            'event:/hold',
            placements: [placed(single('r'), start: 0, length: 48000)],
          ),
        ],
        {'r': src},
      );
      final i = p.start('event:/hold')!;
      expect(renderLeft(i, 2048).every((v) => v == 0), isTrue);
      src.ready = true;
      expect(renderLeft(i, 1024).first, 0);
      expect(renderLeft(i, 1024).first, closeTo(1024 / 48000, 1e-6));
    });

    test('an async instrument starts late, from its first sample', () {
      final src = _Loading(ramp(48000));
      final p = player(
        [
          event(
            'event:/late',
            placements: [
              placed(single('r'), start: 0, length: 48000, timelocked: false),
            ],
          ),
        ],
        {'r': src},
      );
      final i = p.start('event:/late')!;
      expect(renderLeft(i, 2048).every((v) => v == 0), isTrue);
      src.ready = true;
      final l = renderLeft(i, 1024);
      expect(l.first, 0);
      expect(l[100], closeTo(100 / 48000, 1e-6));
    });
  });
}

class _Loading implements LoadingPcmSource {
  _Loading(this.inner);
  final PcmSource inner;
  @override
  bool ready = false;
  @override
  int get channels => inner.channels;
  @override
  int get sampleRate => inner.sampleRate;
  @override
  int get frames => inner.frames;
  @override
  int read(Float32List out, int frame, int count) =>
      ready ? inner.read(out, frame, count) : 0;
}
