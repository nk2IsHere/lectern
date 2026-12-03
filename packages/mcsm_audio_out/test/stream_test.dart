@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_audio_out/prismarine_audio_out.dart';

final slice = convertedSlice('adv_forestTreehouse', season: 's1');

/// Streamed waveforms: open decodes only a head;
/// the feeder decodes ahead; reads match the whole-file decode.
void main() {
  final skip = Directory(slice).existsSync() ? false : 'no slice';
  // The paths that the decoders read, an archive's entries mapped.
  if (skip == false) mapSliceAudio(slice);
  const music =
      'audio/banks/101 Music/noMoreCreepersLinear126_01 {93b1ba5b-a2f8-44af-becb-3046b3c860eb}.ogg';
  final file = sliceDiskPath(slice, music);

  test('the 12 MB music file opens without waiting for its decode and '
      'streams sample-exactly, including a loop back to its start', () async {
    final whole = decodeAudioFile(file);
    // The feeder thread reads the file. Opened through a FIFO, the feeder
    // blocks until the test writes the file into it, which proves that open
    // returned before the decode. Windows has no FIFO and reads the file.
    final tmp = Directory.systemTemp.createTempSync('stream_test');
    var path = file;
    if (!Platform.isWindows) {
      path = '${tmp.path}/music.ogg';
      final r = Process.runSync('mkfifo', [path]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }
    final s = StreamingPcmSource.open(
      path,
      channels: whole.channels,
      sampleRate: whole.sampleRate,
      frames: whole.frames,
    );
    if (path != file) {
      expect(s.ready, isFalse);
      await File(path).writeAsBytes(sliceGameFile(slice, music)!.bytes());
    }
    while (!s.ready) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    tmp.deleteSync(recursive: true);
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
    final f = sliceFiles(
      slice,
      'audio/banks/Common',
    ).map((e) => e.diskPath).firstWhere((p) => p.endsWith('.ogg'));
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
