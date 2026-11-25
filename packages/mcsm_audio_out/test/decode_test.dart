@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_audio_out/prismarine_audio_out.dart';

final slice = convertedSlice('adv_forestTreehouse', season: 's1');

void main() {
  final skip = Directory(slice).existsSync() ? false : 'no slice';

  test(
    'a voice MP3 decodes to its padded FSB length; audio starts after the codec delay',
    () {
      final s = decodeAudioFile(sliceFile(slice, 'audio/voice/367345665.mp3'));
      expect((s.channels, s.sampleRate, s.frames), (1, 44100, 328320));
      var first = -1;
      for (var i = 0; i < s.frames; i++) {
        if (s.samples[i].abs() > 1e-3) {
          first = i;
          break;
        }
      }
      // About 1105 samples of MP3 codec delay, then the line's own lead-in
      // (1141–1583 on four files checked).
      expect(first, inInclusiveRange(1105, 4410));
    },
    skip: skip,
  );

  test('a bank Ogg decodes to its numSamples', () {
    final bank =
        jsonDecode(
              File(
                sliceFile(slice, 'audio/banks/Common/bank.json'),
              ).readAsStringSync(),
            )
            as Map;
    final sample = ((bank['samples'] as List).cast<Map>()).firstWhere(
      (s) => s['file'] != null,
    );
    final s = decodeAudioFile(
      sliceFile(slice, 'audio/banks/Common/${sample['file']}'),
    );
    expect(
      (s.channels, s.sampleRate, s.frames),
      (sample['channels'], sample['rate'], sample['numSamples']),
    );
    expect(s.samples.every((x) => x.isFinite), isTrue);
  }, skip: skip);

  test('garbage is an error naming the file', () {
    final f = File('${Directory.systemTemp.path}/bad.ogg')
      ..writeAsBytesSync([1, 2, 3]);
    expect(() => decodeAudioFile(f.path), throwsA(isA<FormatException>()));
  });
}
