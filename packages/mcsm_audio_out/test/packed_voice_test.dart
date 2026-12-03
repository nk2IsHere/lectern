import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart' show sliceVoiceDir;
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_audio_out/prismarine_audio_out.dart';

void main() {
  // An episode that holds some voice lines of its own, such as a female
  // overlay, reads the rest from its season: the mixer finds every line in
  // one voice folder.
  for (final form in ['folder', 'packed']) {
    test('the voice lines beneath an episode with its own play from its '
        'voice folder ($form)', () {
      final tmp = Directory.systemTemp.createTempSync('packed_voice').path;
      addTearDown(() => Directory(tmp).deleteSync(recursive: true));
      void write(String rel, String text) => File('$tmp/game/$rel')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
      write('s1/metadata.yml', '# the season\n');
      write('s1/audio/voice/Low.mp3', 'the season line');
      write('ep/metadata.yml', 'dependencies: [s1]\n');
      write('ep/audio/voice/Own.mp3', 'the episode line');
      packOverlay('$tmp/game/s1');
      if (form == 'packed') packOverlay('$tmp/game/ep');
      final ep = '$tmp/game/ep';
      final dir = sliceVoiceDir(ep);
      expect(dir, '$ep/audio/voice');
      mapSliceAudio(ep);
      expect(soundExists('$dir/Own.mp3'), isTrue);
      expect(soundExists('$dir/Low.mp3'), isTrue);
      expect(soundExists('$dir/None.mp3'), isFalse);
    });
  }
}
