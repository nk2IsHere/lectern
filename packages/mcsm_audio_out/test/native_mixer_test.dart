@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

final slice = mcsmPath('converted/s1/slices/adv_forestTreehouse');

/// A session over the slice's events and snapshots: starts (with voice
/// lines, resyncs and seeks), parameters, volumes, pauses, stops.
List<(int, AudioCommand)> script(
  SliceAudio audio, {
  int every = 1,
  int limit = 1 << 30,
  int seed = 0,
}) {
  final events = <String, EventDef>{};
  for (final b in audio.banks) {
    for (final MapEntry(:key, :value) in b.byPath.entries) {
      events.putIfAbsent(key, () => value);
    }
  }
  final voices = [
    for (final f in Directory('$slice/audio/voice').listSync())
      if (f.path.endsWith('.mp3')) f.uri.pathSegments.last,
  ]..sort();
  final rnd = math.Random(seed + 7);
  final out = <(int, AudioCommand)>[];
  final paths = events.entries
      .where((e) => e.value.kind != 'snapshot')
      .toList();
  var k = 0;
  for (var i = 0; i < paths.length && k < limit; i += every, k++) {
    final MapEntry(key: path, value: def) = paths[i];
    final t = k * 12000;
    final voice = '${def.json}'.contains('programmer')
        ? voices[k % voices.length]
        : null;
    out.add((
      t,
      k % 5 == 4
          ? StartEvent(k, path, seek: 0.7, resync: 0.5, voice: voice)
          : StartEvent(k, path, voice: voice),
    ));
    for (final p in def.parameters) {
      out.add((
        t + 14400 + rnd.nextInt(9600),
        SetParameter(
          k,
          p.name,
          p.minimum + (p.maximum - p.minimum) * rnd.nextDouble(),
        ),
      ));
    }
    if (k % 3 == 0) out.add((t + 19200, SetVolume(k, 0.5)));
    // A zero volume, dropped on a one-shot with < 0.5 s left (see
    // formats/telltale/sound-runtime.md, "A zero volume near the end is
    // dropped").
    if (k % 4 == 1) out.add((t + 60000, SetVolume(k, 0)));
    if (k % 7 == 0) {
      out.add((t + 24000, SetPaused(k, true)));
      out.add((t + 38400, SetPaused(k, false)));
    }
    out.add((
      t + 72000,
      k.isEven ? StopChannel(k) : StopEvent(k, fade: rnd.nextBool()),
    ));
  }
  var sid = 1000000;
  for (final b in audio.banks) {
    for (final d in b.byPath.values) {
      if (d.kind != 'snapshot' || d.path == null) continue;
      final t = (sid - 1000000) * 48000;
      out.add((t, StartSnapshot(sid, d.path!)));
      for (final p in d.parameters) {
        out.add((
          t + 9600,
          SetSnapshotParameter(
            sid,
            p.name,
            p.minimum + (p.maximum - p.minimum) * rnd.nextDouble(),
          ),
        ));
      }
      out.add((t + 96000, StopSnapshot(sid)));
      sid++;
    }
  }
  // Voice ducking: both voice buses' sidechain taps feed the SFX and music
  // compressors in the same blocks, under SFX events.
  final sfx = [
    for (final e in paths)
      if ((e.value.inputBus?.outputPath ?? '').startsWith('bus:/SFX')) e.key,
  ];
  var id = 2000000;
  var at = out.fold(0, (m, c) => math.max(m, c.$1)) + 96000;
  for (var v = 0; v < 8 && sfx.isNotEmpty; v++) {
    for (final path in [
      'event:/Langs/Character 2D',
      'event:/Langs/Character 2D_Side',
    ]) {
      if (events.containsKey(path)) {
        out.add((
          at,
          StartEvent(
            id++,
            path,
            voice: voices[(v * 3 + path.length) % voices.length],
          ),
        ));
      }
    }
    out.add((at + 2400, StartEvent(id++, sfx[(v * 7) % sfx.length])));
    at += 144000;
  }
  out.sort((a, b) => a.$1.compareTo(b.$1));
  return out;
}

/// Renders [commands] through [engine] in 1024-frame blocks (as capture's
/// LockstepAudio) to [total] frames.
Float32List render(
  AudioRenderer engine,
  List<(int, AudioCommand)> commands,
  int total,
) {
  for (final (at, c) in commands) {
    engine.schedule(c, at: at);
  }
  final out = Float32List(total * 2);
  while (engine.position < total) {
    final p = engine.position;
    final n = math.min(1024, total - p);
    out.setRange(p * 2, (p + n) * 2, engine.render(n));
  }
  return out;
}

void main() {
  final skip = Directory(slice).existsSync() ? false : 'no slice';

  test(
    'the native mixer renders the Dart engine\'s bits',
    () {
      final audio = SliceAudio.load(slice);
      final commands = script(audio, every: 3, limit: 300);
      final total = commands.last.$1 + 4 * 48000;
      final samples = SliceSamples(slice);
      final dart = AudioEngine(
        audio.banks,
        audio.mixer(),
        samples.waveform,
        voices: samples.voice,
      );
      final a = render(dart, commands, total);
      final native = NativeAudioEngine(audio, slice: slice);
      final b = render(native, commands, total);
      final ab = a.buffer.asUint32List(), bb = b.buffer.asUint32List();
      var first = -1, count = 0;
      for (var i = 0; i < ab.length; i++) {
        if (ab[i] != bb[i]) {
          count++;
          if (first < 0) first = i;
        }
      }
      expect(a.any((v) => v != 0), isTrue, reason: 'the session is silent');
      expect(
        count,
        0,
        reason:
            '$count samples differ, the first at frame ${first ~/ 2} (${(first / 2 / 48000).toStringAsFixed(3)} s)',
      );
      expect(native.problems, dart.problems);
      native.dispose();
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 10)),
  );

  test(
    'a moved render head (a capture\'s fast-forward) renders the same bits',
    () {
      final audio = SliceAudio.load(slice);
      final commands = script(audio, every: 9, limit: 60);
      final total = commands.last.$1 + 4 * 48000;
      const start = 48000 * 7 + 123;
      Float32List run(AudioRenderer e) {
        for (final (at, c) in commands) {
          e.schedule(c, at: at);
        }
        e.position = start;
        final out = Float32List((total - start) * 2);
        while (e.position < total) {
          final p = e.position;
          final n = math.min(1024, total - p);
          out.setRange((p - start) * 2, (p - start + n) * 2, e.render(n));
        }
        return out;
      }

      final samples = SliceSamples(slice);
      final a = run(
        AudioEngine(
          audio.banks,
          audio.mixer(),
          samples.waveform,
          voices: samples.voice,
        ),
      );
      final native = NativeAudioEngine(audio, slice: slice);
      final b = run(native);
      expect(native.position, total);
      expect(a.any((v) => v != 0), isTrue);
      final ab = a.buffer.asUint32List(), bb = b.buffer.asUint32List();
      var count = 0;
      for (var i = 0; i < ab.length; i++) {
        if (ab[i] != bb[i]) count++;
      }
      expect(count, 0);
      native.dispose();
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
