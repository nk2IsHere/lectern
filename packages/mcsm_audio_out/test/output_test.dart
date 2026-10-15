import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart' show AudioCommand, StopChannel;
import 'package:mcsm_audio_out/mcsm_audio_out.dart';

void main() {
  group('real-time latency (3d review I3)', () {
    test('a command is heard FMOD 1.06\'s DSP ring after the audio position '
        'it was issued at: '
        '1024 × 4 frames (O: GameApp.exe never sets the buffer size)', () {
      expect(AudioOutput.ring, 4096);
      expect(AudioOutput.commandFrame(1.0), 48000 + 4096);
      expect(AudioOutput.commandFrame(0.5), 24000 + 4096);
    });

    test('the render-ahead (lead + a block) plus the device buffer stays '
        'within the ring, so every command lands sample-exact', () {
      expect(
        AudioOutput.defaultLead * 48000 +
            AudioOutput.defaultBlock +
            AudioOutput.latency * 48000,
        lessThanOrEqualTo(AudioOutput.ring + 1e-9),
      );
    });
  });

  group('the sim isolate\'s sink (perf plan C2)', () {
    test('a command goes to the render isolate at the frame the output '
        'would pick (the audio position read the same way), plus the '
        'frame\'s presentation delay', () async {
      final port = ReceivePort();
      final sink = RemoteAudioSink(port.sendPort, 7, consumed: () => 0.5)
        ..delay = 0.02;
      const c = StopChannel(4);
      sink.command(c, at: 3);
      final msg = await port.first as (String, AudioCommand, int);
      expect(msg.$1, 'cmd');
      expect(msg.$2, isA<StopChannel>().having((x) => x.id, 'id', 4));
      expect(msg.$3, AudioOutput.commandFrame(0.5 + 0.02));
    });

    test(
      'commands keep their order: a shorter delay never schedules a '
      'command before an earlier one (a start, then its parameters)',
      () async {
        final port = ReceivePort();
        final frames = <int>[];
        final done = port.listen(
          (m) => frames.add((m as (String, AudioCommand, int)).$3),
        );
        final sink = RemoteAudioSink(port.sendPort, 7, consumed: () => 0.5)
          ..delay = 0.1;
        sink.command(const StopChannel(1));
        sink.delay = 0.01;
        sink.command(const StopChannel(2));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await done.cancel();
        expect(frames, hasLength(2));
        expect(frames[1], greaterThanOrEqualTo(frames[0]));
      },
    );
  });
}
