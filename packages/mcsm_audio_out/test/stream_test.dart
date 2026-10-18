@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

final slice = mcsmPath('converted/s1/slices/adv_forestTreehouse');

/// Streamed waveforms (REPORT-audio-loading §4): open decodes only a head;
/// the feeder decodes ahead; reads match the whole-file decode.
void main() {
  final skip = Directory(slice).existsSync() ? false : 'no slice';
  final file =
      '$slice/audio/banks/101 Music/noMoreCreepersLinear126_01 {93b1ba5b-a2f8-44af-becb-3046b3c860eb}.ogg';

  test('the 12 MB music file opens fast and streams sample-exactly, '
      'including a loop back to its start', () async {
    final whole = decodeAudioFile(file);
    // The first open loads the native library and starts the feeder (5–11 ms
    // on a loaded machine): time a later one, as in play.
    StreamingPcmSource.open(
      file,
      channels: whole.channels,
      sampleRate: whole.sampleRate,
      frames: whole.frames,
    ).close();
    final sw = Stopwatch()..start();
    final s = StreamingPcmSource.open(
      file,
      channels: whole.channels,
      sampleRate: whole.sampleRate,
      frames: whole.frames,
    );
    // Opening is the feeder's work: the caller doesn't wait.
    expect(sw.elapsedMilliseconds, lessThan(5));
    while (!s.ready) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(s.failed, isFalse);
    expect(
      (s.channels, s.sampleRate, s.frames),
      (whole.channels, whole.sampleRate, whole.frames),
    );
    const block = 960;
    final out = Float32List(block * s.channels);
    // 30 s of blocks, giving the feeder real time between them, then a
    // loop back to frame 0.
    final frames = [
      for (var f = 0; f < s.sampleRate * 30; f += block) f,
      for (var f = 0; f < s.sampleRate; f += block) f,
    ];
    var mismatched = 0;
    for (final f in frames) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
      final n = s.read(out, f, block);
      for (var i = 0; i < n * s.channels; i++) {
        if (out[i] != whole.samples[f * s.channels + i]) {
          mismatched++;
          break;
        }
      }
    }
    expect(s.takeMissing(), 0);
    expect(mismatched, 0);
    s.close();
  }, skip: skip);

  test('an in-memory waveform decodes on the worker: silence until ready, '
      'then the whole-file decode', () async {
    final f =
        '$slice/audio/banks/Common/'
        '${Directory('$slice/audio/banks/Common').listSync().map((e) => e.uri.pathSegments.last).firstWhere((n) => n.endsWith('.ogg'))}';
    final whole = decodeAudioFile(f);
    final s = AsyncPcmSource.start(
      f,
      channels: whole.channels,
      sampleRate: whole.sampleRate,
      frames: whole.frames,
    );
    while (!s.ready) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(s.failed, isFalse);
    final out = Float32List(whole.frames * whole.channels);
    s.read(out, 0, whole.frames);
    expect(out, whole.samples);
  }, skip: skip);
}
