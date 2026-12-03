@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_audio_out/prismarine_audio_out.dart';

final slice = convertedSlice('adv_forestTreehouse', season: 's1');

/// Every frame of [s], read in [chunk]-frame reads.
Float32List readAll(PcmSource s, {int chunk = 997}) {
  final out = Float32List(s.frames * s.channels);
  final buf = Float32List(chunk * s.channels);
  for (var f = 0; f < s.frames; f += chunk) {
    final n = s.read(buf, f, chunk);
    out.setRange(f * s.channels, (f + n) * s.channels, buf);
  }
  return out;
}

void main() {
  final skip = Directory(slice).existsSync() ? false : 'no slice';
  // The paths that the decoders read, an archive's entries mapped.
  if (skip == false) mapSliceAudio(slice);
  final voice = sliceDiskPath(slice, 'audio/voice/367345665.mp3');
  // Each test its own files: a source an earlier test made may still hold
  // its entry (it goes with a garbage collection).
  List<String> sounds(String rel, String ext) => [
    for (final f in sliceFiles(slice, rel))
      if (f.baseName.endsWith(ext)) f.diskPath,
  ]..sort();
  List<String> voices() => sounds('audio/voice', '.mp3');
  List<String> oggs() => sounds('audio/banks/Common', '.ogg');
  String bankOgg() => oggs().first;

  tearDown(PcmCache.clear);

  test('a cached file reads bit for bit as the whole-file decode', () {
    for (final path in [voice, bankOgg()]) {
      final ref = decodeAudioFile(path);
      final src = CachedPcmSource.acquire(path);
      expect(src.wait(), isTrue);
      expect(
        (src.channels, src.sampleRate, src.frames),
        (ref.channels, ref.sampleRate, ref.frames),
      );
      final a = readAll(src), b = readAll(ref);
      expect(a.buffer.asUint32List(), b.buffer.asUint32List());
    }
  }, skip: skip);

  test('a wanted file is decoded ahead: acquiring it later is a hit', () async {
    final voice = voices()[1];
    final before = PcmCache.stats();
    expect(PcmCache.want(voice), anyOf(0, 2));
    final sw = Stopwatch()..start();
    while (PcmCache.want(voice) != 1 && sw.elapsed.inSeconds < 10) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final src = CachedPcmSource.acquire(voice);
    expect(src.wasPreloaded, isTrue);
    expect(src.ready, isTrue);
    final after = PcmCache.stats();
    expect(after.hits - before.hits, 1);
    expect(after.bytes, greaterThan(0));
  }, skip: skip);

  test('a source not ready yet plays silence with the bank format until its '
      'decode lands', () async {
    final path = oggs()[3];
    final src = CachedPcmSource.acquire(
      path,
      channels: 2,
      sampleRate: 48000,
      frames: 123,
    );
    if (!src.wasPreloaded && !src.ready) {
      expect(src.frames, 123);
      final b = Float32List(16)..fillRange(0, 16, 1);
      expect(src.read(b, 0, 8), 8);
      expect(b.every((v) => v == 0), isTrue);
    }
    final sw = Stopwatch()..start();
    while (!src.ready && sw.elapsed.inSeconds < 10) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(src.ready, isTrue);
    expect(src.frames, decodeAudioFile(path).frames);
  }, skip: skip);

  test('a scene change drops what nobody holds or wanted since the change '
      'before; a held entry stays', () async {
    final ogg = oggs()[4];
    final voice = voices()[2];
    final held = CachedPcmSource.acquire(voice)..wait();
    final sw = Stopwatch()..start();
    while (PcmCache.want(ogg) != 1 && sw.elapsed.inSeconds < 10) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    // Wanted in the scene just left: kept through one change.
    PcmCache.sceneChanged();
    final dropped = PcmCache.stats().dropped;
    PcmCache.sceneChanged();
    // The unheld one is gone (asked again it queues anew); the held one
    // stays (its source is alive).
    expect(PcmCache.stats().dropped, greaterThan(dropped));
    expect(PcmCache.want(ogg), anyOf(0, 2));
    expect(PcmCache.want(voice), 1);
    expect(held.ready, isTrue);
    expect(readAll(held).length, held.frames * held.channels);
  }, skip: skip);

  test('over budget the least recently used unheld entries go', () async {
    PcmCache.budget = 1;
    try {
      final before = PcmCache.stats();
      final done = before.decoded + 2;
      PcmCache.want(oggs()[5]);
      PcmCache.want(oggs()[6]);
      final sw = Stopwatch()..start();
      while (PcmCache.stats().decoded < done && sw.elapsed.inSeconds < 10) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final after = PcmCache.stats();
      expect(after.decoded, greaterThanOrEqualTo(done));
      expect(after.dropped - before.dropped, greaterThanOrEqualTo(2));
      expect(after.bytes, lessThanOrEqualTo(before.bytes));
    } finally {
      PcmCache.budget = PcmCache.defaultBudget;
    }
  }, skip: skip);
}
