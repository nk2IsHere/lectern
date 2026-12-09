@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

final slice = convertedSlice('ep201_male', season: 's2');
const music = 'event:/Music/Menu/MUS_MakeIt_105_Main';

void main() {
  final skip = Directory(slice).existsSync() ? false : 'no slice';

  test('the menu music stopped through its Stop Trigger plays its ending and '
      'ends within 21 s', () {
    final a = SliceAudio.load(slice);
    final e = sliceNativeEngine(a, slice: slice);
    const stopAt = 10 * 48000, total = 34 * 48000;
    e
      ..schedule(const StartEvent(1, music), at: 0)
      ..schedule(stopChannel(1), at: stopAt);
    final out = Float32List(total * 2);
    while (e.position < total) {
      final p = e.position;
      final n = math.min(1024, total - p);
      out.setRange(p * 2, (p + n) * 2, e.render(n));
    }
    e.dispose();
    double level(int from, int to) {
      var s = 0.0;
      for (var i = from * 96000; i < to * 96000; i++) {
        s += out[i] * out[i];
      }
      return math.sqrt(s / ((to - from) * 96000));
    }

    final seconds = [for (var s = 0; s < 34; s++) level(s, s + 1)];
    // ignore: avoid_print
    print(
      'levels by second: ${seconds.map((x) => x.toStringAsFixed(4)).join(' ')}',
    );
    expect(level(12, 20), greaterThan(0.01), reason: 'the ending plays');
    expect(level(31, 34), lessThan(1e-4), reason: 'the music has ended');
  }, skip: skip);
}
