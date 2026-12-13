import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:test/test.dart';

import 'support/event_json.dart';

AudioEngine engine() => fmodEngine(
  [
    EventBank.fromJson({
      'events': [
        event(
          'event:/a',
          outputPath: 'bus:/',
          placements: [placed(single('a'), start: 0, length: 48000)],
          parameters: [parameter('P')],
        ),
      ],
    }, name: 'Test'),
  ],
  fmodMixerGraph(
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
  (w) => constant(0.5, 48000),
);

void main() {
  group('engine', () {
    test('a command applies at its frame, inside a block', () {
      final e = engine()..schedule(const StartEvent(1, 'event:/a'), at: 1000);
      final out = e.render(2048);
      expect(out[999 * 2], 0);
      expect(out[1000 * 2], closeTo(0.5, 1e-6));
      expect(e.position, 2048);
    });

    // A paused channel (FMOD SetPaused: the bridge's scene time scale below
    // 0.01): silent and not advancing; resumed in place.
    test('a paused instance is silent and holds its position', () {
      final e = engine()..apply(const StartEvent(1, 'event:/a'));
      e.render(1000);
      final at = e.instance(1)!.cursor;
      e.apply(const SetPaused(1, true));
      expect(e.render(1000).every((x) => x == 0), isTrue);
      expect(e.instance(1)!.cursor, at);
      e.apply(const SetPaused(1, false));
      expect(e.render(1000)[0], closeTo(0.5, 1e-6));
    });

    // FMOD 1.09 ends a paused instance on an immediate stop (its nested
    // snapshots let go in that update); a fade-out stop waits for the
    // resume (docs/formats/telltale/fmod-runtime.md "Paused instances").
    test('an immediate stop ends a paused instance; a fade-out stop waits '
        'for the resume', () {
      final e = engine()
        ..apply(const StartEvent(1, 'event:/a'))
        ..apply(const StartEvent(2, 'event:/a'));
      e.render(1000);
      e
        ..apply(const SetPaused(1, true))
        ..apply(const SetPaused(2, true))
        ..apply(const StopEvent(1, fade: false))
        ..apply(const StopEvent(2));
      e.render(1024);
      expect(e.instance(1), isNull);
      expect(e.instance(2), isNotNull);
      e.apply(const SetPaused(2, false));
      e.render(1024);
      expect(e.instance(2), isNull);
    });

    test('a command for a frame already rendered applies at the head', () {
      final e = engine();
      e.render(1024);
      e.schedule(const StartEvent(1, 'event:/a'), at: 10);
      expect(e.render(1024)[0], closeTo(0.5, 1e-6));
    });

    test('volume, parameters and stop address an instance by id; unknown ids '
        'are problems', () {
      final e = engine()..apply(const StartEvent(7, 'event:/a'));
      e.apply(channelVolume(7, 0.5));
      e.apply(const SetParameter(7, 'P', 0.4));
      e.render(1024);
      expect(e.render(1024)[100], closeTo(0.25, 1e-6));
      expect(e.instance(7)!.parameter('P'), closeTo(0.4, 1e-9));
      e.apply(const StopEvent(7, fade: false));
      e.render(1024);
      expect(e.instance(7), isNull);
      e.apply(channelVolume(99, 1));
      expect(e.problems, contains(contains('99')));
    });

    test('commands to an instance that already finished are ignored, not '
        'problems (the exe\'s audio thread drops them too)', () {
      final e = engine()..apply(const StartEvent(3, 'event:/a'));
      e.render(48000 + 2048);
      expect(e.instance(3), isNull);
      e
        ..apply(channelVolume(3, 0.5))
        ..apply(const SetParameter(3, 'P', 1))
        ..apply(stopChannel(3));
      expect(e.problems, isEmpty);
    });

    test('renders are deterministic', () {
      Float32List run() {
        final e = engine()..schedule(const StartEvent(1, 'event:/a'), at: 300);
        return e.render(4096);
      }

      expect(run(), run());
    });
  });

  test('writeWav writes a 48 kHz stereo float WAV of the frames', () {
    final dir = Directory.systemTemp.createTempSync('wav');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/a.wav');
    final w = WavWriter(f.path)
      ..add(Float32List.fromList([0.5, -0.5, 0.25, -0.25]))
      ..add(Float32List.fromList([1, 1]));
    w.close();
    final b = f.readAsBytesSync();
    final h = ByteData.sublistView(b);
    expect(String.fromCharCodes(b.sublist(0, 4)), 'RIFF');
    expect(h.getUint16(20, Endian.little), 3); // IEEE float
    expect(h.getUint16(22, Endian.little), 2);
    expect(h.getUint32(24, Endian.little), 48000);
    expect(h.getUint32(40, Endian.little), 3 * 8); // 3 frames
    expect(h.getFloat32(44 + 8, Endian.little), 0.25);
    expect(w.frames, 3);
  });

  group('audio clock (spec: runtime time = audible time)', () {
    test('advances by the consumed time minus the output latency', () {
      var consumed = 0.0;
      final c = AudioClock(consumed: () => consumed, latency: 0.05);
      expect(c.now(), 0);
      consumed = 1.0;
      expect(c.now(), closeTo(0.95, 1e-12));
    });

    test('never runs backwards (an underrun stalls it)', () {
      final seq = [0.2, 0.3, 0.25, 0.25, 0.4];
      var k = 0;
      final c = AudioClock(consumed: () => seq[k++]);
      final seen = [for (var i = 0; i < seq.length; i++) c.now()];
      expect(seen, [0.2, 0.3, 0.3, 0.3, 0.4]);
    });
  });

  test('lockstep audio follows the runtime clock: after 1/60 s steps the WAV '
      'holds the played time × 48000 frames; commands land at their time', () {
    final dir = Directory.systemTemp.createTempSync('lock');
    addTearDown(() => dir.deleteSync(recursive: true));
    final w = WavWriter('${dir.path}/audio.wav');
    final a = LockstepAudio(engine(), wav: w);
    a.command(const StartEvent(1, 'event:/a'), at: 0.1);
    var t = 0.0;
    final firstSounding = <int>[];
    for (var i = 0; i < 30; i++) {
      t += 1 / 60;
      final before = a.engine.position;
      a.advanceTo(t);
      expect(a.engine.position, (t * 48000).round());
      if (firstSounding.isEmpty && a.engine.position > 4800) {
        firstSounding.add(before);
      }
    }
    w.close();
    expect(w.frames, (t * 48000).round());
    expect((a.engine as AudioEngine).instance(1), isNotNull);
  });

  group('Telltale channel rules (REPORT-bridge.md §2)', () {
    AudioEngine teng(List<Map<String, Object?>> events) => fmodEngine(
      [
        EventBank.fromJson({'events': events}, name: 'Test'),
      ],
      fmodMixerGraph(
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
      (w) => ramp(480000),
    );
    Map<String, Object?> oneShot(
      String path,
      int frames, {
      List<Map<String, Object?>> parameters = const [],
    }) => event(
      path,
      outputPath: 'bus:/',
      placements: [
        placed(single('r', frames: frames), start: 0, length: frames),
      ],
      parameters: parameters,
    );

    test('a start seeks only past the 0.5 s resync tolerance', () {
      final e = teng([oneShot('event:/a', 96000)]);
      e.apply(startChannel(1, 'event:/a', seek: 0.4, resync: 0.5));
      expect(e.instance(1)!.cursor, 0);
      e.apply(startChannel(2, 'event:/a', seek: 0.75, resync: 0.5));
      expect(e.instance(2)!.cursor, 36000);
      // Past the end: it doesn't play.
      e.apply(startChannel(3, 'event:/a', seek: 2.5, resync: 0.5));
      expect(e.instance(3), isNull);
    });

    test('a Telltale stop lets a one-shot with < 0.5 s left ring out', () {
      final e = teng([oneShot('event:/a', 48000)]);
      e.apply(const StartEvent(1, 'event:/a'));
      e.render(48000 - 12000);
      e.apply(stopChannel(1));
      e.render(1024);
      expect(e.instance(1), isNotNull);
      expect(e.render(1024)[100], isNot(0));
    });

    test('… otherwise sets Stop Trigger to 1 when the event has it', () {
      final e = teng([
        oneShot('event:/m', 480000, parameters: [parameter('Stop Trigger')]),
      ]);
      e.apply(const StartEvent(1, 'event:/m'));
      e.render(1024);
      e.apply(stopChannel(1));
      e.render(1024);
      expect(e.instance(1)!.parameter('Stop Trigger'), 1);
      expect(e.instance(1)!.isDone, isFalse);
    });

    test('an immediate stop ends an event at once, never through Stop '
        'Trigger, and still lets a one-shot with < 0.5 s left ring out '
        '(Minecraft2.exe)', () {
      final e = teng([
        oneShot('event:/m', 480000, parameters: [parameter('Stop Trigger')]),
        oneShot('event:/a', 48000),
      ]);
      e
        ..apply(const StartEvent(1, 'event:/m'))
        ..apply(const StartEvent(2, 'event:/a'));
      e.render(48000 - 12000);
      e
        ..apply(stopChannel(1, immediate: true))
        ..apply(stopChannel(2, immediate: true));
      e.render(1024);
      expect(e.instance(1), isNull);
      expect(e.instance(2), isNotNull);
    });

    test('a looping event whose Stop Trigger drives nothing stops on the '
        'Telltale stop; one whose loop reads it and a one-shot only get '
        'the parameter (mus_PreviouslyOn, Ep102)', () {
      Map<String, Object?> looping(String path, {String? condition}) => event(
        path,
        outputPath: 'bus:/',
        placements: [
          placed(single('r', frames: 48000), start: 0, length: 48000),
        ],
        parameters: [parameter('Stop Trigger')],
        transitions: [
          transition(
            kind: 'loop',
            start: 0,
            end: 48000,
            destination: 0,
            parameter: condition,
            maximum: 0.5,
          ),
        ],
      );
      final e = teng([
        looping('event:/Music/mus_PreviouslyOn'),
        looping('event:/loopDriven', condition: 'Stop Trigger'),
        oneShot(
          'event:/sting',
          480000,
          parameters: [parameter('Stop Trigger')],
        ),
      ]);
      for (final (id, path) in [
        (1, 'event:/Music/mus_PreviouslyOn'),
        (2, 'event:/loopDriven'),
        (3, 'event:/sting'),
      ]) {
        e.apply(StartEvent(id, path));
      }
      e.render(1024);
      expect(
        [
          for (final id in [1, 2, 3]) stopsByTrigger(e.instance(id)!.def),
        ],
        [false, true, true],
      );
      for (final id in [1, 2, 3]) {
        e.apply(stopChannelOf(id, e.instance(id)!.def));
      }
      e.render(4096);
      expect(e.instance(1), isNull);
      for (final id in [2, 3]) {
        expect(e.instance(id)!.parameter('Stop Trigger'), 1);
        expect(e.instance(id)!.isDone, isFalse);
      }
    });

    test('a voice (dialog channel) measures time left on its sound, not the '
        'timeline: > 0.5 s left stops it, < 0.5 s rings out '
        '(EventDialogChannel overrides length/position)', () {
      AudioEngine veng() => fmodEngine(
        [
          EventBank.fromJson({
            'events': [
              event(
                'event:/Langs/Character 2D',
                outputPath: 'bus:/',
                parameters: [
                  parameter(
                    'LangRes Trigger',
                    instruments: [
                      {
                        'start': 0.0,
                        'length': 1.00001,
                        'instrument': programmer(),
                      },
                    ],
                  ),
                ],
              ),
            ],
          }, name: 'Test'),
        ],
        fmodMixerGraph(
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
        (w) => null,
        voices: (f) => constant(0.5, 4 * 48000, mono: true),
      );
      const path = 'event:/Langs/Character 2D';
      final a = veng()..apply(startChannel(1, path, voice: 'v.mp3'));
      a.render(48000);
      a.apply(stopChannel(1));
      a.render(1024);
      expect(a.instance(1), isNull, reason: '3 s left: stopped');

      final b = veng()..apply(startChannel(1, path, voice: 'v.mp3'));
      b.render(4 * 48000 - 12000);
      b.apply(stopChannel(1));
      b.render(1024);
      expect(b.instance(1), isNotNull, reason: '0.25 s left: rings out');
      expect(b.render(1024)[100], isNot(0));

      // A zero volume (the contribution ending: a block end, a master cut's
      // next clip) is dropped with less than 0.5 s left …
      final z = veng()..apply(startChannel(1, path, voice: 'v.mp3'));
      z.render(4 * 48000 - 12000);
      z.apply(channelVolume(1, 0));
      expect(z.render(1024)[100], isNot(0), reason: '0.25 s left: plays on');
      // … and mutes the line with more.
      final y = veng()..apply(startChannel(1, path, voice: 'v.mp3'));
      y.render(48000);
      y.apply(channelVolume(1, 0));
      y.render(1024);
      expect(y.render(1024).every((v) => v == 0), isTrue, reason: '3 s left');
      // A volume sent before the instance has played is its start volume
      // (setVolume comes before start()), never dropped: a short one-shot
      // that a muted chore starts stays silent
      // [ORACLE ep108 amb_takeOutYellowMember_1].
      final s = teng([oneShot('event:/a', 12000)])
        ..apply(const StartEvent(1, 'event:/a'))
        ..apply(channelVolume(1, 0));
      s.render(1024);
      expect(s.render(1024).every((v) => v == 0), isTrue, reason: 'muted');

      // The start check also takes the sound's length: a desired position past
      // the 4 s line doesn't play (a master cut's next clip entering a line's
      // block after the sound has ended) …
      final c = veng()
        ..apply(startChannel(1, path, voice: 'v.mp3', seek: 4.2, resync: 0.5));
      expect(c.instance(1), isNull);
      // … one inside it seeks only the timeline: the programmer instrument
      // on its parameter sheet plays the whole line (oracle, FMOD 1.06).
      final d = veng()
        ..apply(startChannel(1, path, voice: 'v.mp3', seek: 3.0, resync: 0.5));
      d.render(1024);
      expect(d.instance(1)!.slotLeft, closeTo(4 - 1024 / 48000, 1e-6));
    });

    test('… otherwise stops with fade-out', () {
      final e = teng([oneShot('event:/a', 480000)]);
      e.apply(const StartEvent(1, 'event:/a'));
      e.render(1024);
      e.apply(stopChannel(1));
      e.render(1024);
      expect(e.instance(1), isNull);
    });
  });

  test('a line whose speaker has no Dialog Event plays as the low-level '
      'channel the exe makes: into bus:/Voice, not Character 2D\'s '
      'bus:/Voice/Langs, mono at sqrt(1/2) a side (ORACLE 2026-11-01: '
      'Ep107 greeters)', () {
    Map<String, Object?> bus(String guid, String? out, double db) => {
      'guid': guid,
      'kind': out == null ? 'MBUS' : 'GBUS',
      'output': out,
      'volume': db,
      'pitch': 0.0,
      'inputChannelLayout': 3,
      'effects': <Object?>[],
      'sends': <Object?>[],
      'properties': <Object?>[],
    };
    final banks = [
      EventBank.fromJson({
        'events': [
          event(
            'event:/Langs/Character 2D',
            outputPath: 'bus:/Voice/Langs',
            parameters: [
              parameter(
                'LangRes Trigger',
                instruments: [
                  {'start': 0.0, 'length': 1.00001, 'instrument': programmer()},
                ],
              ),
              parameter('Langs Reverb'),
            ],
          ),
        ],
      }, name: 'Test'),
    ];
    addLowLevelVoice(banks, 'voice');
    final d = banks.first.byPath[lowLevelVoicePath]!;
    expect(d.inputBus!.outputPath, 'bus:/Voice');
    expect(d.parameters.map((p) => p.name), ['LangRes Trigger']);
    final e = fmodEngine(
      banks,
      fmodMixerGraph(
        {
          'buses': [
            bus('m', null, 0),
            bus('voice', 'm', 0),
            // Langs at -6 dB: the low-level line skips it.
            bus('langs', 'voice', -6),
          ],
        },
        paths: {
          'm': 'bus:/',
          'voice': 'bus:/Voice',
          'langs': 'bus:/Voice/Langs',
        },
      ),
      (w) => null,
      voices: (f) => constant(0.5, 48000, mono: true),
    )..apply(startChannel(1, lowLevelVoicePath, voice: 'v.mp3'));
    final out = e.render(4800);
    expect(out[2000], closeTo(0.5 * 0.70710678, 1e-5));
    expect(out[2001], closeTo(0.5 * 0.70710678, 1e-5));
    expect(e.problems, isEmpty);
  });
}
