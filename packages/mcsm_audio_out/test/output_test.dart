import 'package:flutter_test/flutter_test.dart';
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
}
