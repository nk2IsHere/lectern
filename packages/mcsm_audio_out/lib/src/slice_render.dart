import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show SliceSeed;
import 'package:prismarine_audio_out/prismarine_audio_out.dart';

import 'samples.dart';

/// The Dart mixer of a slice on a [RenderIsolate]: an [AudioEngine] that
/// takes [AudioCommand]s with the frame they apply at.
abstract final class SliceRenderIsolate {
  /// Spawns the isolate for [slice]. With a `stream` the isolate keeps it
  /// `lead` seconds ahead. `trace` is the file of the audio trace, `cached`
  /// plays bank waveforms and voice lines from the decoded-audio cache.
  /// `extraBanks` load after the slice's banks ([SliceAudio.load]).
  static Future<RenderIsolate> spawn(
    String slice, {
    List<String> extraBanks = const [],
    int seed = 0,
    int? stream,
    double lead = 0,
    int block = 960,
    String? trace,
    bool cached = false,
  }) {
    final overlays = SliceSeed.of(slice);
    return RenderIsolate.spawn(
      (host) => _SliceRenderer(
        host,
        overlays.adopt(),
        extraBanks,
        seed,
        trace,
        cached,
      ),
      stream: stream,
      lead: lead,
      block: block,
    );
  }
}

/// The slice mixer's messages.
extension SliceRenderCommands on RenderIsolate {
  /// Applies [c] at frame [at] (at the render head when null or past).
  void command(AudioCommand c, {int? at}) => send(('cmd', c, at));

  /// A scene change: the render isolate lets go of cached sources nobody
  /// plays (the sim tells the decoded-audio cache itself: [PcmCache]).
  void sceneChanged() => send(('scene',));
}

class _SliceRenderer implements IsolateRenderer {
  _SliceRenderer(
    this.host,
    String slice,
    List<String> extraBanks,
    int seed,
    String? tracePath,
    bool cached,
  ) {
    final audio = SliceAudio.load(slice, extraBanks: extraBanks);
    final streaming = host.stream != null;
    // Real time (self-filling) streams FMOD's streamed waveforms; requested
    // blocks (tests, offline) decode them whole.
    samples = SliceSamples(slice, extraBanks: extraBanks)
      ..streaming = streaming
      ..cached = cached;
    // The command lookahead (spec R8): a start's files are asked of the
    // decoded-audio cache when its command arrives, about FMOD's ring
    // (85 ms) before it applies.
    lookahead = cached && streaming
        ? AudioPrefetch(audio.banks, slice: slice, want: PcmCache.want)
        : null;
    engine = audio.engine(samples.waveform, voices: samples.voice, seed: seed);
    // The audio trace (`--profile`: <dir>/audio.jsonl): each block's render
    // time and the lead it started with, each load; stamped with the wall
    // clock (µs) and the stream's consumed time.
    // Written synchronously in small batches: dispose kills the isolate.
    traceSink = tracePath == null
        ? null
        : (File(
            tracePath,
          )..parent.createSync(recursive: true)).openSync(mode: FileMode.write);
    if (traceSink != null) samples.trace = trace;
  }

  final RenderHost host;
  late final SliceSamples samples;
  late final AudioPrefetch? lookahead;
  late final AudioEngine engine;
  late final RandomAccessFile? traceSink;
  final traceBuf = StringBuffer();
  var traceBlocks = 0;
  final seen = <String>{};

  void trace(Map<String, Object?> m) {
    final sink = traceSink;
    if (sink == null) return;
    traceBuf.writeln(
      jsonEncode({
        'w': DateTime.now().microsecondsSinceEpoch,
        'c': (host.consumed() * 1000).round() / 1000,
        ...m,
      }),
    );
    if (traceBuf.length > 8192) {
      sink.writeStringSync(traceBuf.toString());
      traceBuf.clear();
    }
  }

  void problems() {
    for (final p in engine.problems) {
      if (seen.add(p)) host.problem(p);
    }
  }

  @override
  Float32List render(int frames) {
    final out = host.stream;
    if (out == null) {
      final b = engine.render(frames);
      problems();
      return b;
    }
    final ahead = traceSink == null
        ? 0.0
        : host.pushedFrames / 48000 - host.consumed();
    final sw = Stopwatch()..start();
    final b = engine.render(frames);
    // A block slower than its own duration eats into the lead.
    final ms = sw.elapsedMicroseconds / 1000;
    if (traceSink != null) {
      trace({
        'k': 'b',
        'ms': (ms * 100).round() / 100,
        'lead': (ahead * 1e4).round() / 10,
      });
      // The cache's state about once a second.
      if (++traceBlocks % 50 == 0) {
        trace({'k': 'cache', ...PcmCache.stats().toJson()});
      }
    }
    if (ms > frames / 48) {
      host.problem(
        'audio render: a $frames-frame block took '
        '${ms.toStringAsFixed(1)} ms',
      );
    }
    problems();
    for (final (what, file, ms) in samples.slowLoads) {
      host.problem('audio $what: $file took ${ms.toStringAsFixed(1)} ms');
    }
    samples.slowLoads.clear();
    if (out.takeUnderruns() > 0) {
      host.problem('audio underrun at ${host.consumed().toStringAsFixed(3)} s');
    }
    final lost = samples.takeMissing();
    if (lost > 0) {
      host.problem('audio stream underrun: $lost frames not decoded in time');
    }
    return b;
  }

  @override
  void receive(Object? message) {
    switch (message) {
      case ('cmd', final AudioCommand c, final int? at):
        if (lookahead case final l? when c is StartEvent) {
          l.event(c.path);
          if (c.sound case final v?) l.voice(v);
        }
        at == null ? engine.apply(c) : engine.schedule(c, at: at);
      case ('scene',):
        // A scene change (the sim's audio preload, which already told the
        // cache): the cached sources nobody plays are let go.
        samples.forgetCached();
        lookahead?.sceneChanged();
        engine.player.forgetSamples();
        trace({'k': 'scene', ...PcmCache.stats().toJson()});
    }
  }

  @override
  void stop() {
    traceSink?.writeStringSync(traceBuf.toString());
    traceSink?.closeSync();
  }
}
