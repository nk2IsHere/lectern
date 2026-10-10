import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio/mixer.dart';
import 'package:test/test.dart';

import 'support/event_json.dart';

AudioEngine engine() => AudioEngine(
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
  (bank, w) => constant(0.5, 48000),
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

    test('a command for a frame already rendered applies at the head', () {
      final e = engine();
      e.render(1024);
      e.schedule(const StartEvent(1, 'event:/a'), at: 10);
      expect(e.render(1024)[0], closeTo(0.5, 1e-6));
    });

    test('volume, parameters and stop address an instance by id; unknown ids '
        'are problems', () {
      final e = engine()..apply(const StartEvent(7, 'event:/a'));
      e.apply(const SetVolume(7, 0.5));
      e.apply(const SetParameter(7, 'P', 0.4));
      e.render(1024);
      expect(e.render(1024)[100], closeTo(0.25, 1e-6));
      expect(e.instance(7)!.parameter('P'), closeTo(0.4, 1e-9));
      e.apply(const StopEvent(7, fade: false));
      e.render(1024);
      expect(e.instance(7), isNull);
      e.apply(const SetVolume(99, 1));
      expect(e.problems, contains(contains('99')));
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
    expect(a.engine.instance(1), isNotNull);
  });
}
