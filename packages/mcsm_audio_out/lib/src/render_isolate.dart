import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:mcsm_audio/mcsm_audio.dart';

import 'fill_loop.dart';
import 'samples.dart';

/// An [AudioEngine] for a slice on its own isolate: commands go in (with the
/// frame they apply at). With a [spawn] `stream` (flutter_soloud's buffer
/// stream, initialised on the main isolate) the isolate keeps it [lead]
/// seconds ahead by itself, pushing through `SoLoudIsolate` — UI-isolate
/// hitches no longer starve it; without one, [render] requests come back as
/// [blocks].
class RenderIsolate {
  RenderIsolate._(
    this._isolate,
    this._send,
    this._blocks,
    this._problems,
    this._ports,
    this._exited,
  );

  static Future<RenderIsolate> spawn(
    String slice, {
    int seed = 0,
    SoundHash? stream,
    double lead = 0,
    int block = 960,
  }) async {
    final reply = ReceivePort(), errors = ReceivePort(), exit = ReceivePort();
    final isolate = await Isolate.spawn(
      _main,
      (slice, seed, reply.sendPort, stream?.hash, lead, block),
      onError: errors.sendPort,
      onExit: exit.sendPort,
    );
    final blocks = StreamController<Float32List>();
    final problems = StreamController<String>.broadcast();
    final ready = Completer<SendPort>();
    reply.listen((m) {
      switch (m) {
        case ('ready', final SendPort p):
          ready.complete(p);
        case ('block', final TransferableTypedData t) when !blocks.isClosed:
          blocks.add(t.materialize().asFloat32List());
        case ('problem', final String s) when !problems.isClosed:
          problems.add(s);
      }
    });
    // A crash in the isolate stops the audio: name it.
    errors.listen((e) {
      if (!problems.isClosed) problems.add('render isolate error: $e');
    });
    return RenderIsolate._(isolate, await ready.future, blocks, problems, [
      reply,
      errors,
      exit,
    ], exit.first);
  }

  final Isolate _isolate;
  final SendPort _send;
  final List<ReceivePort> _ports;
  final Future<Object?> _exited;
  final StreamController<Float32List> _blocks;
  final StreamController<String> _problems;

  /// Rendered blocks, in request order.
  Stream<Float32List> get blocks => _blocks.stream;
  Stream<String> get problems => _problems.stream;

  /// The isolate's command port (another isolate's sink sends to it).
  SendPort get commandPort => _send;

  /// Applies [c] at frame [at] (at the render head when null or past).
  void command(AudioCommand c, {int? at}) => _send.send(('cmd', c, at));

  /// Asks for the next [frames] frames.
  void render(int frames) => _send.send(('render', frames));

  /// Stops the isolate's fill loop, waits for it to exit, then closes the
  /// ports and streams: nothing it sent late reaches a closed stream, and
  /// nothing is pushed once this completes.
  Future<void> dispose() async {
    _send.send(('stop',));
    _isolate.kill(priority: Isolate.beforeNextEvent);
    await _exited.timeout(const Duration(seconds: 2), onTimeout: () => null);
    for (final p in _ports) {
      p.close();
    }
    // Not awaited: a close only completes once a listener sees it.
    unawaited(_blocks.close());
    unawaited(_problems.close());
  }

  static void _main((String, int, SendPort, int?, double, int) args) {
    final (slice, seed, reply, stream, lead, block) = args;
    final audio = SliceAudio.load(slice);
    // Real time (self-filling) streams FMOD's streamed waveforms; requested
    // blocks (tests, offline) decode them whole.
    final samples = SliceSamples(slice)..streaming = stream != null;
    final seen = <String>{};
    final engine = AudioEngine(
      audio.banks,
      audio.mixer(),
      samples.waveform,
      voices: samples.voice,
      seed: seed,
    );
    void problems() {
      for (final p in engine.problems) {
        if (seen.add(p)) reply.send(('problem', p));
      }
    }

    // Self-filling: push straight into the main isolate's buffer stream (its
    // native engine is process-wide; SoLoudIsolate is safe off the main
    // isolate once SoLoud.instance.init ran there).
    FillLoop? fill;
    if (stream != null) {
      // flutter_soloud 5.2.0 (pinned) marks SoLoudIsolate experimental.
      // ignore: experimental_member_use
      final bindings = SoLoudIsolate.instance.bindings;
      // An extension type over the int: the cast is free.
      final hash = stream as SoundHash;
      fill = FillLoop(
        consumed: () => bindings.getStreamTimeConsumed(hash).value,
        render: (frames) {
          final sw = Stopwatch()..start();
          final b = engine.render(frames);
          // A block slower than its own duration eats into the lead.
          final ms = sw.elapsedMicroseconds / 1000;
          if (ms > frames / 48) {
            reply.send((
              'problem',
              'audio render: a $frames-frame block took '
                  '${ms.toStringAsFixed(1)} ms',
            ));
          }
          problems();
          for (final (what, file, ms) in samples.slowLoads) {
            reply.send((
              'problem',
              'audio $what: $file took ${ms.toStringAsFixed(1)} ms',
            ));
          }
          samples.slowLoads.clear();
          final lost = samples.takeMissing();
          if (lost > 0) {
            reply.send((
              'problem',
              'audio stream underrun: $lost frames not decoded in time',
            ));
          }
          return b;
        },
        push: (b) => bindings.addAudioDataStream(
          stream,
          b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes),
        ),
        lead: lead,
        block: block,
        // Each distinct failure once (a broken voice may throw every block).
        onError: (e, st) {
          if (seen.add('render error: $e')) {
            reply.send((
              'problem',
              'audio render failed (silent block): $e\n$st',
            ));
          }
        },
      );
    }
    final port = ReceivePort();
    reply.send(('ready', port.sendPort));
    fill?.start();
    port.listen((m) {
      switch (m) {
        case ('cmd', final AudioCommand c, final int? at):
          at == null ? engine.apply(c) : engine.schedule(c, at: at);
        case ('render', final int frames):
          final b = engine.render(frames);
          reply.send(('block', TransferableTypedData.fromList([b])));
          problems();
        case ('stop',):
          fill?.stop();
          port.close();
      }
    });
  }
}
